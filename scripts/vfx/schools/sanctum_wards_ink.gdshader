shader_type spatial;
render_mode cull_back, depth_draw_never, diffuse_burley;

uniform bool impression = false;
uniform float rise = 1.0;
uniform float phase = 1.0;
uniform float spent = 0.0;
varying float parcel_height;
varying float inhale;

void vertex() {
	parcel_height = VERTEX.y;
	float t = impression ? phase : rise;
	float s = UV2.x + 0.11 * (1.0 - UV.x);
	float settled = smoothstep(s, s + 0.66, t);
	float load = sin(PI * smoothstep(0.0, 0.41, t));
	float felt = clamp((phase - 0.10 * UV.x) / 0.9, 0.0, 1.0);
	inhale = sin(PI * smoothstep(0.0, 0.94, felt));
	// A slow squeeze, not loose smoke travelling across the torso. Two
	// low folds tuck radially into the garment and concentrate at their mouths.
	float breath = 0.5 + 0.5*cos(1.60*TIME - 0.74*UV.x);
	float loose = (0.20 + 0.22*(1.0-UV.x))*(1.0-settled);
	float pinch = max(inhale, 0.58*breath*settled);
	vec3 squeeze = vec3(1.0 + loose + 0.055*load - 0.16*pinch, 1.0-0.18*pinch, 1.0+loose-0.13*pinch);
	squeeze.xz *= 1.0 - 0.17*spent*spent;
	VERTEX *= squeeze;
	VERTEX.y -= 0.11*(1.0-settled)*(0.7+0.3*UV.x) + 0.017*pinch;
	NORMAL = normalize(NORMAL/squeeze);
}

float cloud(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 k = dot(i, vec2(43.31, 87.19)) + vec4(0, 43.31, 87.19, 130.50);
	vec4 h = fract(sin(k) * 9327.24);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

void fragment() {
	float u = UV.x;
	vec2 flow = vec2(u*2.8 + 0.38*inhale, parcel_height*7.2 + UV2.y);
	float density = cloud(flow);
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float path = smoothstep(0.005, 0.76, facing);
	float ends = smoothstep(0.0, 0.17, u) * (1.0 - smoothstep(0.89, 1.0, u));
	// A loaded upper lip and a pale wash share one broad brushstroke.
	float lip = smoothstep(0.04, 0.63, sin(TAU*UV.y) + 0.38*(density-0.5));
	float wet = (impression ? 0.39 : 0.66) + 0.15*inhale;
	float fade = impression ? smoothstep(0.0, 0.14, phase) * (1.0 - smoothstep(0.61, 1.0, phase)) : 1.0;
	vec3 ink = mix(vec3(0.014, 0.074, 0.092), vec3(0.34, 0.76, 0.67), lip);
	ALBEDO = ink * (0.68 + 0.32*density);
	EMISSION = ink * (0.12 + 0.37*lip + 0.15*inhale);
	ROUGHNESS = 0.89;
	SPECULAR = 0.12;
	// The side wall doesn't vanish when the eye moves off the face.
	ALPHA = wet*fade*ends*(0.69 + 0.31*density)*(0.85 + 0.15*path)*(1.0-smoothstep(0.09, 1.0, spent));
}

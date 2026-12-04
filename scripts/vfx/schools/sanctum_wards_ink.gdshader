shader_type spatial;
render_mode cull_back, depth_draw_never, diffuse_burley;

uniform bool impression = false;
uniform float rise = 1.0;
uniform float phase = 1.0;
uniform float spent = 0.0;
varying vec3 parcel;
varying float inhale;
varying float settled;

void vertex() {
	parcel = VERTEX;
	float t = impression ? phase : rise;
	float s = UV2.x + 0.11 * (1.0 - UV.x);
	settled = smoothstep(s, s + 0.66, t);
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
	vec2 flow = vec2(u*3.4 + 0.38*inhale, parcel.y*10.0 + UV2.y);
	float fold = cloud(flow);
	float density = 0.68 * fold + 0.32 * cloud(flow * 2.63 + vec2(0.7, fold));
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float path = smoothstep(0.005, 0.76, facing);
	float ends = smoothstep(0.0, 0.29, u) * (1.0 - smoothstep(0.76, 1.0, u));
	float pocket = 0.35 + 0.65*smoothstep(0.14, 0.85, density);
	float wet = (impression ? 0.14 : 0.28) + 0.27*inhale;
	float fade = impression ? smoothstep(0.0, 0.14, phase) * (1.0 - smoothstep(0.61, 1.0, phase)) : 1.0;
	ALBEDO = mix(vec3(0.055, 0.23, 0.235), vec3(0.56, 0.81, 0.70), density * path);
	EMISSION = vec3(0.095, 0.24, 0.21) * pocket * (0.66 + 0.55 * inhale);
	ROUGHNESS = 0.89;
	SPECULAR = 0.12;
	// The side wall doesn't vanish when the eye moves off the face.
	ALPHA = wet*fade*ends*pocket*(0.77 + 0.23*path)*(1.0-smoothstep(0.09, 1.0, spent));
}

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
	float breath = sin(1.55 * TIME - 0.9 * UV.x + 0.21 * UV2.y);
	float loose = (0.23 + 0.26 * (1.0 - UV.x)) * (1.0 - settled);
	VERTEX.xz *= 0.965 + loose + 0.072 * load - 0.13 * inhale + 0.03 * breath;
	VERTEX.xz *= 1.0 - 0.17 * spent * spent;
	VERTEX.y -= (0.13 * (1.0 - settled) - 0.02 * inhale) * (0.7 + 0.3 * UV.x);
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
	vec2 flow = vec2(u * 3.4 - 0.18 * TIME - 0.9 * phase, parcel.y * 10.0 + UV2.y);
	float fold = cloud(flow);
	float density = 0.68 * fold + 0.32 * cloud(flow * 2.63 + vec2(0.7, fold));
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float path = smoothstep(0.005, 0.76, facing);
	float ends = smoothstep(0.0, 0.29, u) * (1.0 - smoothstep(0.76, 1.0, u));
	float pocket = smoothstep(0.15, 0.88, density + 0.16 * path);
	float suspended = 0.32 + 0.13 * sin(TIME * 1.55 - 0.9 * u);
	float wet = (impression ? 0.15 : suspended) + 0.53 * inhale;
	float fade = impression ? smoothstep(0.0, 0.14, phase) * (1.0 - smoothstep(0.61, 1.0, phase)) : 1.0;
	ALBEDO = mix(vec3(0.055, 0.23, 0.235), vec3(0.56, 0.81, 0.70), density * path);
	EMISSION = vec3(0.095, 0.24, 0.21) * pocket * (0.66 + 0.55 * inhale);
	ROUGHNESS = 0.89;
	SPECULAR = 0.12;
	ALPHA = wet * fade * ends * pocket * (0.06 + 0.94 * path) * (1.0 - smoothstep(0.09, 1.0, spent));
}

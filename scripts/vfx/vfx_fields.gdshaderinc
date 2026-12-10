// Shared periodic field and three-stop optical palette. No screen-space noise.
uniform sampler2D noise_texture : filter_linear_mipmap, repeat_enable;
uniform vec4 hot_color : source_color = vec4(1.0, 0.96, 0.82, 1.0);
uniform vec4 mid_color : source_color = vec4(1.0, 0.19, 0.015, 1.0);
uniform vec4 edge_color : source_color = vec4(0.12, 0.018, 0.09, 1.0);
uniform float hot_hdr : hint_range(2.5, 4.0) = 3.3;
uniform float mid_hdr : hint_range(0.2, 2.0) = 1.1;
uniform float noise_scale : hint_range(0.1, 12.0) = 2.4;
uniform vec2 uv_speed = vec2(0.13, -0.75);
uniform float dissolve_progress : hint_range(0.0, 1.0) = 0.0;
uniform float charge_progress : hint_range(0.0, 1.0) = 0.0;
uniform float energy_strength : hint_range(0.0, 2.0) = 1.0;

float vfx_hash3(vec3 p) {
	p = mod(p, vec3(32.0));
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}
float vfx_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	return mix(
		mix(mix(vfx_hash3(i), vfx_hash3(i + vec3(1,0,0)), f.x),
			mix(vfx_hash3(i + vec3(0,1,0)), vfx_hash3(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(vfx_hash3(i + vec3(0,0,1)), vfx_hash3(i + vec3(1,0,1)), f.x),
			mix(vfx_hash3(i + vec3(0,1,1)), vfx_hash3(i + vec3(1,1,1)), f.x), f.y), f.z);
}
vec3 vfx_ramp(float heat) {
	vec3 edge_to_mid = mix(edge_color.rgb * 0.12, mid_color.rgb * mid_hdr,
		smoothstep(0.08, 0.58, heat));
	return mix(edge_to_mid, hot_color.rgb * hot_hdr, smoothstep(0.72, 0.98, heat));
}
float vfx_cut(float mask, float progress) {
	float threshold = mix(-0.08, 1.08, clamp(progress, 0.0, 1.0));
	return smoothstep(threshold - 0.018, threshold + 0.018, mask);
}

shader_type spatial;
// Localized organic blood splots & drip streaks drawn on exact worn armor/body
// geometry via next_pass. Never floats outside the silhouette and never paints
// the entire character/corpse flat solid red.
render_mode blend_mix, depth_draw_never, cull_back, specular_disabled;

uniform vec4 tint_color : source_color = vec4(0.32, 0.012, 0.010, 1.0);
uniform vec4 edge_color : source_color = vec4(0.58, 0.036, 0.024, 1.0);
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float max_opacity : hint_range(0.0, 1.0) = 0.92;
uniform int splat_count = 0;
uniform vec4 splats[8];
uniform vec4 splat_seeds[8];

varying vec3 v_obj_pos;

float _fast_noise(vec3 p) {
	vec3 s = sin(p) * cos(p.yzx * 1.31 + vec3(1.7, 3.1, 2.3));
	return clamp(0.5 + 0.35 * (s.x + s.y + s.z), 0.0, 1.0);
}

void vertex() {
	v_obj_pos = VERTEX;
}

void fragment() {
	if (amount <= 0.001 || splat_count <= 0) {
		discard;
	}
	int limit = min(splat_count, 4);
	float mask = 0.0;
	for (int i = 0; i < 4; i++) {
		if (i >= limit) {
			break;
		}
		vec3 center = splats[i].xyz;
		float r = splats[i].w;
		if (r <= 0.001) {
			continue;
		}
		vec3 rel = v_obj_pos - center;
		float raw_d2 = dot(rel, rel);
		float max_r = r * 2.5;
		if (raw_d2 > max_r * max_r) {
			continue;
		}
		float seed = splat_seeds[i].x;
		float drip_len = splat_seeds[i].y;
		float strength = splat_seeds[i].z;

		vec3 shaped = rel;
		if (shaped.y < 0.0 && drip_len > 0.001) {
			float streak = _fast_noise(vec3(rel.x * 18.0 + seed * 5.0, rel.y * 3.5, rel.z * 18.0 + seed * 9.0));
			shaped.y /= 1.0 + drip_len * smoothstep(0.35, 0.78, streak) * 3.4;
		}
		float n = _fast_noise(v_obj_pos * 10.0 + vec3(seed * 7.3, seed * 3.1, seed * 5.7));
		float warped_d = length(shaped) + (n - 0.5) * r * 0.85;
		float core = smoothstep(r * 1.22, r * 0.34, warped_d);
		mask = max(mask, core * strength);
	}
	float alpha = clamp(mask, 0.0, 1.0) * clamp(amount, 0.0, 1.0) * max_opacity;
	if (alpha < 0.03) {
		discard;
	}
	ALBEDO = mix(edge_color.rgb, tint_color.rgb, smoothstep(0.18, 0.72, mask));
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	ALPHA = alpha;
}

shader_type spatial;
// Localized organic blood splots & drip streaks drawn on exact worn armor/body
// geometry via next_pass. Never floats outside the silhouette and never paints
// the entire character/corpse flat solid red.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled;

uniform vec4 tint_color : source_color = vec4(0.32, 0.012, 0.010, 1.0);
uniform vec4 edge_color : source_color = vec4(0.58, 0.036, 0.024, 1.0);
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float max_opacity : hint_range(0.0, 1.0) = 0.92;
uniform int splat_count = 0;
uniform vec4 splats[8];
uniform vec4 splat_seeds[8];

varying vec3 v_obj_pos;

float _hash3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float _noise3(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = _hash3(i + vec3(0.0, 0.0, 0.0));
	float n100 = _hash3(i + vec3(1.0, 0.0, 0.0));
	float n010 = _hash3(i + vec3(0.0, 1.0, 0.0));
	float n110 = _hash3(i + vec3(1.0, 1.0, 0.0));
	float n001 = _hash3(i + vec3(0.0, 0.0, 1.0));
	float n101 = _hash3(i + vec3(1.0, 0.0, 1.0));
	float n011 = _hash3(i + vec3(0.0, 1.0, 1.0));
	float n111 = _hash3(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	float nxy0 = mix(nx00, nx10, f.y);
	float nxy1 = mix(nx01, nx11, f.y);
	return mix(nxy0, nxy1, f.z);
}

float _fbm3(vec3 p) {
	float v = _noise3(p) * 0.65;
	v += _noise3(p * 2.13 + vec3(17.1, 31.7, 11.3)) * 0.35;
	return v;
}

void vertex() {
	v_obj_pos = VERTEX;
}

void fragment() {
	if (amount <= 0.001 || splat_count <= 0) {
		discard;
	}
	float mask = 0.0;
	for (int i = 0; i < 8; i++) {
		if (i >= splat_count) {
			break;
		}
		vec3 center = splats[i].xyz;
		float r = splats[i].w;
		if (r <= 0.001) {
			continue;
		}
		vec3 rel = v_obj_pos - center;
		float raw_d = length(rel);
		if (raw_d > r * 2.8) {
			continue;
		}
		float seed = splat_seeds[i].x;
		float drip_len = splat_seeds[i].y;
		float strength = splat_seeds[i].z;

		// Organic downward blood drip streaks running below the wound site.
		vec3 shaped = rel;
		if (shaped.y < 0.0 && drip_len > 0.001) {
			float streak = _noise3(vec3(rel.x * 22.0 + seed * 5.0, rel.y * 4.0, rel.z * 22.0 + seed * 9.0));
			float pull = 1.0 + drip_len * smoothstep(0.34, 0.78, streak) * 3.8;
			shaped.y /= pull;
		}
		float n = _fbm3(v_obj_pos * 10.5 + vec3(seed * 7.3, seed * 3.1, seed * 5.7));
		float warped_d = length(shaped) + (n - 0.5) * r * 0.90;
		float core = smoothstep(r * 1.25, r * 0.34, warped_d);

		// Satellite blood droplets spattered around the main splot.
		float drop_zone = smoothstep(r * 2.65, r * 0.85, raw_d);
		float speck = _noise3(v_obj_pos * 28.0 + vec3(seed * 13.7, seed * 19.3, seed * 11.1));
		float drops = smoothstep(0.66, 0.76, speck) * drop_zone * 0.95;

		mask = max(mask, max(core, drops) * strength);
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

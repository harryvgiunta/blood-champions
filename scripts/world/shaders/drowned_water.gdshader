shader_type spatial;
// Black tidewater & outer storm ocean for The Drowned Causeway.
// GL Compatibility safe: zero SCREEN_TEXTURE / DEPTH_TEXTURE reads.
render_mode blend_mix, cull_disabled;

uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D foam_map : filter_linear_mipmap, repeat_enable;

uniform vec4 deep_color : source_color = vec4(0.016, 0.039, 0.055, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.047, 0.110, 0.141, 1.0);
uniform vec4 sky_reflect : source_color = vec4(0.427, 0.553, 0.631, 1.0);
uniform vec4 foam_color : source_color = vec4(0.78, 0.88, 0.92, 1.0);
uniform vec3 moon_dir = vec3(-0.428885, 0.406737, -0.806613);

uniform float swell_amp = 0.024;
uniform float ripple_scale = 0.105;
uniform float ripple_speed = 0.055;
uniform float ripple_strength = 0.42;
uniform float base_alpha : hint_range(0.0, 1.0) = 0.78;
uniform float shore_foam_boost = 1.0;
// Arena-local (scaled by XZ_SCALE) octagonal dais rim & flooded basin extents for shoreline foam.
uniform float dais_radius = 19.6;
uniform vec2 court_half = vec2(58.0, 41.5);

varying vec3 v_world;
varying vec3 v_local;
varying float v_swell;

void vertex() {
	v_local = VERTEX;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float w1 = sin(v_world.x * 0.24 + TIME * 1.15 + sin(v_world.z * 0.18) * 0.8);
	float w2 = cos(v_world.z * 0.31 - TIME * 0.92 + v_world.x * 0.11);
	v_swell = 0.58 * w1 + 0.42 * w2;
	VERTEX.y += v_swell * swell_amp;
}

void fragment() {
	// Dual counter-scrolling normal ripples + swirling caustic distortion.
	vec2 flow_a = TIME * ripple_speed * vec2(0.85, 0.32);
	vec2 flow_b = TIME * ripple_speed * vec2(-0.48, 0.74);
	vec2 uv_a = v_world.xz * ripple_scale + flow_a;
	vec2 uv_b = v_world.xz * ripple_scale * 1.72 + flow_b;

	vec3 n_a = texture(normal_map, uv_a).xyz * 2.0 - 1.0;
	vec3 n_b = texture(normal_map, uv_b).xyz * 2.0 - 1.0;
	vec3 foam_a = texture(foam_map, v_world.xz * 0.085 + flow_a * 0.72 + n_a.xy * 0.035).rgb;
	vec3 foam_b = texture(foam_map, v_world.xz * 0.145 - flow_b * 0.58 + n_b.xy * 0.025).rgb;

	vec2 slope = (n_a.xy * 0.58 + n_b.xy * 0.42) * ripple_strength;
	slope += (foam_a.gb - 0.5) * 0.11;
	vec3 world_n = normalize(vec3(slope.x, 1.0, slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);

	// Crisp Fresnel sky reflection & moonlit specular glitter trail.
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - v_world);
	float ndv = clamp(dot(world_n, view_dir), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 3.4);

	vec3 refl_dir = reflect(-view_dir, world_n);
	vec3 l_dir = normalize(moon_dir);
	float moon_spec = pow(max(dot(refl_dir, l_dir), 0.0), 84.0);
	float moon_sheen = pow(max(dot(refl_dir, l_dir), 0.0), 14.0);

	// Swirling caustics & reactive wave-crest shimmer.
	float caustics = foam_a.g * foam_b.g * 1.45;
	vec3 water_col = mix(deep_color.rgb, shallow_color.rgb, clamp(0.32 + caustics * 0.85 + v_swell * 0.18, 0.0, 1.0));
	water_col = mix(water_col, sky_reflect.rgb * 0.82, fresnel * 0.76);
	water_col += sky_reflect.rgb * moon_sheen * 0.18;

	// Shoreline / dais / seawall & crest lacy sea-foam (analytic arena-local mask, zero depth texture).
	vec2 ap = abs(v_local.xz);
	float d_oct = max(max(ap.x, ap.y), (ap.x + ap.y) * 0.70710678);
	float dais_ring = 1.0 - smoothstep(0.0, 2.8, abs(d_oct - dais_radius));
	float ramp_ring = 1.0 - smoothstep(0.0, 3.2, abs(ap.y - court_half.y));
	float wall_ring = smoothstep(court_half.x - 3.6, court_half.x + 0.4, ap.x);
	float shore = clamp(max(dais_ring, max(ramp_ring * 0.9, wall_ring)) * shore_foam_boost, 0.0, 1.0);

	float lace = clamp(foam_a.r * 0.65 + foam_b.r * 0.52, 0.0, 1.0);
	float crest_foam = smoothstep(0.42, 0.88, v_swell * 0.55 + foam_a.b * 0.55) * lace * 0.42;
	float shore_foam = smoothstep(0.22, 0.72, shore * (0.45 + 0.95 * lace) + 0.14 * sin(TIME * 2.2 + d_oct * 0.7));
	float foam = clamp(max(shore_foam * 0.86, crest_foam), 0.0, 1.0);

	ALBEDO = mix(water_col, foam_color.rgb, foam);
	ROUGHNESS = mix(0.06, 0.48, foam);
	SPECULAR = mix(0.88, 0.25, foam);
	METALLIC = mix(0.06, 0.0, foam);
	EMISSION = sky_reflect.rgb * (fresnel * 0.12 + moon_spec * 0.85) + foam_color.rgb * foam * 0.12;
	ALPHA = clamp(base_alpha + fresnel * 0.18 + foam * 0.22, 0.0, 1.0);
}

shader_type spatial;
// Sweeping 3D crashing Surge Wave crest shader for The Drowned Causeway.
// GL Compatibility safe: rolling vertex curl, churning abyssal teal-black wall,
// frothy lacy white-cyan foam crest, and glowing moonlight wave-lip rim.
render_mode blend_mix, cull_disabled;

uniform sampler2D foam_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_enable;

uniform vec4 abyss_color : source_color = vec4(0.016, 0.068, 0.095, 1.0);
uniform vec4 mid_color : source_color = vec4(0.065, 0.245, 0.305, 1.0);
uniform vec4 crest_color : source_color = vec4(0.86, 0.96, 0.99, 1.0);
uniform vec4 rim_color : source_color = vec4(0.58, 0.86, 0.98, 1.0);

uniform float flow_speed = 1.65;
uniform float curl_amp = 0.24;
uniform float surge_intensity = 1.0;

varying vec3 v_world;
varying vec2 v_uv;
varying float v_crest;

void vertex() {
	v_uv = UV;
	// UV.y = 0 at trough base, 1 at curling top lip.
	float crest_h = clamp(UV.y, 0.0, 1.0);
	float phase = UV.x * 14.0 + TIME * (flow_speed * 3.1);
	float chop = sin(phase) * 0.55 + cos(UV.x * 23.0 - TIME * flow_speed * 4.2) * 0.45;
	// Forward curling overhang lip and boiling crest turbulence.
	float curl = pow(crest_h, 1.65) * curl_amp;
	VERTEX.y += (0.08 + 0.14 * crest_h) * chop * curl_amp;
	VERTEX.z -= curl * (0.78 + 0.22 * sin(phase * 0.7));
	VERTEX.x += sin(crest_h * 6.28318 - TIME * flow_speed * 2.4) * 0.06 * curl_amp;

	v_crest = crest_h;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float t = TIME * flow_speed;
	vec2 uv_rise = vec2(v_uv.x * 2.8, v_uv.y * 1.4 - t * 0.52);
	vec2 uv_shear = vec2(v_uv.x * 4.6 + t * 0.36, v_uv.y * 2.2 - t * 0.78);

	vec3 foam_a = texture(foam_map, uv_rise).rgb;
	vec3 foam_b = texture(foam_map, uv_shear + (foam_a.gb - 0.5) * 0.12).rgb;
	vec3 nrm_a = texture(normal_map, uv_rise * 1.35).rgb;
	vec3 nrm_b = texture(normal_map, uv_shear * 1.15).rgb;

	// Churning dark abyssal base transitioning into translucent storm-teal barrel.
	float churn = clamp(0.55 * foam_a.g + 0.45 * foam_b.g, 0.0, 1.0);
	vec3 body = mix(abyss_color.rgb, mid_color.rgb, smoothstep(0.10, 0.78, v_crest + churn * 0.28));

	// Frothy white-cyan foam tongues tearing down from the curling wave crest.
	float lace = clamp(foam_a.r * 0.68 + foam_b.r * 0.58, 0.0, 1.0);
	float lip_foam = smoothstep(0.46, 0.88, v_crest + lace * 0.44 - 0.12);
	float streak_foam = smoothstep(0.54, 0.88, lace * (0.55 + 0.75 * v_crest) + foam_b.b * 0.25);
	float foam = clamp(max(lip_foam, streak_foam * 0.82), 0.0, 1.0);

	// Grazing Fresnel + crest lip moonlight rim so oncoming walls read with visceral impact.
	float fresnel = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.4);
	float lip_glow = smoothstep(0.62, 0.98, v_crest) * (0.55 + 0.45 * lace);

	// Soft feathering at lateral ends & water contact base.
	float side_fade = smoothstep(0.0, 0.08, v_uv.x) * (1.0 - smoothstep(0.92, 1.0, v_uv.x));
	float base_fade = smoothstep(0.0, 0.12, v_crest + foam_a.b * 0.08);
	float top_tatter = 1.0 - smoothstep(0.86, 1.0, v_crest - lace * 0.16);

	ALBEDO = mix(body, crest_color.rgb, foam);
	ROUGHNESS = mix(0.09, 0.44, foam);
	SPECULAR = mix(0.85, 0.25, foam);
	METALLIC = 0.0;
	vec3 n_blend = normalize((nrm_a * 2.0 - 1.0) + (nrm_b * 2.0 - 1.0));
	NORMAL_MAP = n_blend * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(1.15, 0.45, foam);
	EMISSION = rim_color.rgb * (fresnel * 0.58 + lip_glow * 0.62) * surge_intensity
		+ crest_color.rgb * foam * 0.22 * surge_intensity;
	ALPHA = clamp(mix(0.76, 0.97, foam) * side_fade * base_fade * top_tatter, 0.0, 1.0);
}

shader_type spatial;
// Aged leaf on the coping, arch ribs, horns and fire bowls. Change the
// starting patch per casting without breaking the shared MultiMesh batch.
uniform sampler2D weather : filter_linear_mipmap, repeat_enable;
uniform sampler2D tool_marks : hint_normal, filter_linear_mipmap, repeat_enable;

void vertex() {
	UV += fract(MODEL_MATRIX[3].xz * vec2(0.137, 0.219));
}

void fragment() {
	vec3 patina = texture(weather, UV * 1.25).rgb;
	float grain = texture(weather, UV * vec2(4.0, 13.0)).b;
	float worn = smoothstep(0.32, 0.78, patina.r * 0.55 + patina.b * 0.3 + grain * 0.15);
	vec3 leaf = mix(vec3(0.79, 0.47, 0.13), vec3(0.31, 0.13, 0.048), worn);
	ALBEDO = mix(leaf, vec3(0.066, 0.143, 0.133), smoothstep(0.61, 0.84, worn * patina.g));
	NORMAL_MAP = texture(tool_marks, UV * 3.6).rgb;
	NORMAL_MAP_DEPTH = 0.14 + 0.28 * worn;
	METALLIC = 0.63 - 0.31 * worn;
	ROUGHNESS = 0.19 + 0.28 * worn + 0.16 * grain;
	EMISSION = ALBEDO * (0.46 - 0.34 * worn);
}

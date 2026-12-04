shader_type spatial;
render_mode blend_mix, cull_back, specular_disabled, shadows_disabled;
#include "res://scripts/vfx/schools/infernal_rites_flow.gdshaderinc"

void vertex() {
	vec3 moved = VERTEX;
	vec3 space;
	float heat;
	vec2 cast_scale = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	move_skin(moved, UV2, COLOR.rgb, TIME, 1.0, cast_scale, space, heat);
	VERTEX = moved;
	sulphur_space = space;
	live_heat = heat;
}

void fragment() {
	vec3 p = sulphur_space * 3.7;
	float broad = clinker(p);
	float fold = clinker(p * 2.3 + broad * 1.7);
	// The obscuring downwind side is a rough olive-grey veil over a more
	// transparent, sulphurous hot side. Grazing sightlines die, not glow.
	float roll = smoothstep(0.25, 0.78, broad * 0.74 + fold * 0.26);
	float thickness = smoothstep(0.025, 0.71, dot(normalize(NORMAL), VIEW));
	ALBEDO = mix(vec3(0.095, 0.077, 0.091), vec3(0.44, 0.32, 0.13), roll);
	EMISSION = mix(vec3(0.036, 0.017, 0.022), vec3(0.19, 0.107, 0.023), roll) * live_heat;
	ROUGHNESS = 1.0;
	ALPHA = live_heat * thickness * (0.15 + 0.51 * roll) * smoothstep(0.09, 0.4, fold + 0.12 * broad);
}

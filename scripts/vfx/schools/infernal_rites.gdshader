shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
#include "res://scripts/vfx/schools/infernal_rites_flow.gdshaderinc"

void vertex() {
	vec3 moved = VERTEX;
	vec3 space;
	float heat;
	vec2 cast_scale = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	move_skin(moved, UV2, COLOR.rgb, TIME, 0.0, cast_scale, space, heat);
	VERTEX = moved;
	sulphur_space = space;
	live_heat = heat;
}

void fragment() {
	int kind = int(UV2.y + 0.5);
	if (kind == DROP || kind == ASH) {
		// A pellet and its wake span only a few pixels. The loft and cooling
		// clock carry the hot toe/dark tail; neither needs a 3D noise field.
		float hot = (kind == DROP ? 0.94 : 0.50) * live_heat;
		ALBEDO = mix(vec3(0.09, 0.056, 0.061), vec3(0.94, 0.43, 0.074), hot);
		EMISSION = vec3(1.03, 0.31, 0.048) * hot * hot;
		ROUGHNESS = 0.94;
		SPECULAR = 0.06;
	} else {
		vec3 p = sulphur_space * 3.3;
		float pore = clinker(p);
		float stria = folded_strata(p, pore);
		float fault = 1.0 - smoothstep(0.034, 0.16, abs(pore + (stria - 0.5) * 0.38 - 0.49));
		vec3 soot = mix(vec3(0.060, 0.061, 0.075), vec3(0.186, 0.115, 0.105), stria);
		float kiln = COLOR.b;
		if (kind == SLAG) {
			// The chipped banks stay cold; only the recessed glass burns.
			float hot = (kiln > 0.8 ? 0.76 + 0.22 * pore : 0.085 * fault) * live_heat;
			ALBEDO = mix(soot, vec3(0.47, 0.65, 0.19), hot);
			EMISSION = vec3(0.51, 0.94, 0.18) * hot * hot;
			ROUGHNESS = 0.91 - 0.52 * hot;
			SPECULAR = 0.27;
		} else {
			float chamber = smoothstep(0.23, 0.78, pore * 0.76 + stria * 0.24 + (kiln - 0.68) * 0.80);
			float hot = clamp((0.31 * fault + chamber * 0.84) * kiln * live_heat, 0.0, 1.0);
			vec3 fire = mix(vec3(0.42, 0.085, 0.038), vec3(0.83, 0.76, 0.22), hot);
			ALBEDO = mix(soot, fire, hot);
			EMISSION = fire * hot * (gather ? 0.38 : 0.96);
			if (!gather) { EMISSION += vec3(0.83, 0.42, 0.082) * fault * kiln; }
			ROUGHNESS = 0.99 - 0.12 * hot;
			SPECULAR = 0.06;
		}
	}
}

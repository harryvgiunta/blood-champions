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
	vec3 p = sulphur_space * 3.3;
	float pore = clinker(p);
	float stria = clinker(p * 2.42 + vec3(pore * 1.72, -pore, pore * 1.3));
	float fault = 1.0 - smoothstep(0.034, 0.16, abs(pore + (stria - 0.5) * 0.51 - 0.49));
	float kiln = COLOR.b;
	float chamber = smoothstep(0.23, 0.78, (pore * 0.70 + stria * 0.30) + (kiln - 0.68) * 0.80);
	float hot = clamp((0.16 * fault + chamber * 0.84) * kiln + fault * kiln * 0.15, 0.0, 1.0);
	if (kind == SLAG) {
		// Above the trench the crust is cold; the glass in the actual groove
		// stays incandescent. Chipped flanks reflect the surrounding scene.
		hot = kiln > 0.8 ? 0.76 + 0.22 * pore : 0.085 * fault;
	}
	if (kind == DROP || kind == ASH) {
		// Strip the incandescent grain from its thin, darker cinder wake.
		// live_heat is extinguished only once the grain has come to rest.
		hot = kind == DROP ? 0.80 + 0.20 * chamber : 0.35 + 0.40 * chamber;
	}
	hot *= live_heat;
	vec3 soot = mix(vec3(0.060, 0.061, 0.075), vec3(0.186, 0.115, 0.105), stria);
	vec3 flesh = mix(soot, vec3(0.39, 0.075, 0.056), smoothstep(0.07, 0.42, hot));
	ALBEDO = mix(flesh, vec3(0.64, 0.39, 0.113), smoothstep(0.40, 0.92, hot));
	vec3 deep = vec3(0.38, 0.053, 0.026) * smoothstep(0.07, 0.58, hot);
	vec3 fire = vec3(0.55, 0.30, 0.043) * smoothstep(0.39, 0.82, hot);
	vec3 sulphur = vec3(0.11, 0.30, 0.11) * smoothstep(0.67, 0.94, hot);
	EMISSION = deep + fire + sulphur;
	if (kind == DROP || kind == ASH) {
		ALBEDO = mix(vec3(0.09, 0.056, 0.061), vec3(0.94, 0.43, 0.074), hot);
		EMISSION = vec3(1.43, 0.29, 0.028) * hot * hot + vec3(0.19, 0.54, 0.22) * pow(hot, 4.0);
	} else if (kind == SLAG) {
		ALBEDO = mix(soot, vec3(0.47, 0.65, 0.19), hot);
		EMISSION = vec3(0.51, 0.94, 0.18) * hot * hot;
	} else if (gather) {
		// A compressed, dull coal. Reserve the bright liquid seams for flight.
		ALBEDO = mix(soot, vec3(0.45, 0.31, 0.13), hot);
		EMISSION *= 0.38;
	} else {
		EMISSION += vec3(0.83, 0.42, 0.082) * fault * kiln;
	}
	ROUGHNESS = kind == SLAG ? 0.91 - 0.52 * hot : 0.99 - 0.12 * hot;
	SPECULAR = kind == SLAG ? 0.27 : 0.06;
}

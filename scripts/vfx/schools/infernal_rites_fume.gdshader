shader_type spatial;
render_mode blend_mix, cull_back, specular_disabled, shadows_disabled;
#include "res://scripts/vfx/schools/infernal_rites_flow.gdshaderinc"

void vertex() {
	vec3 moved = VERTEX;
	vec3 space;
	float heat;
	vec2 cast_scale = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	move_skin(moved, UV2, COLOR.rgb, TIME, mantle ? 1.0 : 0.0, cast_scale, space, heat);
	VERTEX = moved;
	sulphur_space = space;
	live_heat = heat;
}

void fragment() {
	int kind = int(UV2.y + 0.5);
	vec3 p = sulphur_space * 3.4;
	// Keep one advected coarse fold. Fine grain on top of a soft alpha
	// silhouette costs more than it communicates from the shoulder camera.
	float broad = 0.5;
	float curl = 0.58;
	if (kind != STEAM) {
		broad = clinker(p);
		curl = broad * 0.80 + folded_strata(p, broad) * 0.20;
	}
	float body = smoothstep(0.20, 0.77, curl);
	float facing = max(dot(normalize(NORMAL), VIEW), 0.0);
	float depth = smoothstep(0.06 + 0.23 * (1.0 - body), 0.80, facing);
	if (kind == BORE) {
		// A narrow continuous discharge with torn, travelling ion bands.
		// The wider green-grey corona has holes; never envelope a clear lane.
		float band = abs(fract(p.y * 0.43 + broad * 0.86 + p.z * 0.22) * 2.0 - 1.0);
		float ion = smoothstep(0.19, 0.85, 0.54 * band + 0.46 * body);
		vec3 violet = vec3(0.14, 0.076, 0.21);
		vec3 acid = mix(vec3(0.29, 0.69, 0.14), vec3(0.87, 1.0, 0.48), ion);
		ALBEDO = mix(violet, acid, mantle ? 0.19 + 0.41 * ion : 0.82);
		EMISSION = acid * (mantle ? 0.08 + 0.30 * ion : 0.49 + 0.58 * ion);
		ALPHA = depth * (mantle ? 0.09 + 0.32 * ion * body : 0.64 + 0.26 * ion);
	} else {
		bool released = kind == JET || kind == THROAT || kind == SURGE || kind == ROLL;
		// Fire goes out before the gas loses its mass. The downwind rolls
		// outlast the incandescent front and dissolve to blue-black soot.
		float fuel = released ? 1.0 - smoothstep(0.19, 0.75, phase) : 0.66;
		if (kind == STEAM) { fuel = 0.15; }
		float hot = smoothstep(0.22, 0.76, curl + COLOR.b * 0.22) * fuel;
		if (mantle) { hot *= 0.63; }
		vec3 ash = mix(vec3(0.067, 0.063, 0.088), vec3(0.33, 0.34, 0.29), body);
		vec3 sulphur = mix(vec3(0.41, 0.14, 0.043), vec3(0.91, 0.82, 0.25), body);
		ALBEDO = mix(ash, sulphur, hot);
		EMISSION = ash * 0.12 + sulphur * hot * hot * (mantle ? 0.45 : 1.24);
		float density = released ? 0.40 + 0.43 * body : 0.25 + 0.49 * body;
		ALPHA = clamp(live_heat * depth * density * smoothstep(0.13, 0.48, curl), 0.0, 1.0);
	}
	ROUGHNESS = 1.0;
}

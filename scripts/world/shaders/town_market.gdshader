shader_type spatial;
// Opaque throughout, including the dark bottle glass. Let the actual sky,
// sun and counter lamp draw the highlights. Cloth and sprigs have two faces.
render_mode cull_disabled, diffuse_lambert_wrap;
#include "woodwind.gdshaderinc"

uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
varying flat int finish;

void vertex() {
	// UV2: dye/finish index (TownMarket), wind allowance in metres.
	finish = int(UV2.x + 0.5);
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92,
			lessThanEqual(COLOR.rgb, vec3(0.04045)));
	}
	if (UV2.y > 0.0) {
		vec2 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
		float gust = wind_pressure(world, TIME);
		float ripple = sin(dot(world, vec2(3.6, 1.9)) - 3.1*TIME + VERTEX.y*2.1);
		VERTEX.xz += bend_axis(MODEL_MATRIX) * (UV2.y * (gust + ripple * 0.23));
		VERTEX.y += UV2.y * (gust*0.38 + ripple*0.18);
	}
}

// Sizes below are in pattern space, not screen pixels.
float stroke(float distance_to_line, float radius, float aa) {
	return 1.0 - smoothstep(radius-aa, radius+aa, abs(distance_to_line));
}

void fragment() {
	vec3 dye = COLOR.rgb;
	float rough = 0.81;
	float metal = 0.0;
	float sheen = 0.30;
	// The loom and the timber share the town's seamless brush field. Sample
	// outside the branches so the gradients still work at material borders.
	vec4 fibre = texture(grain, UV);
	vec2 aa = clamp(fwidth(UV)*0.55, vec2(0.001), vec2(0.15));
	vec3 braid = OUTPUT_IS_SRGB ? vec3(1.0,0.73,0.28) : vec3(1.0,0.49,0.064);
	vec3 indigo = OUTPUT_IS_SRGB ? vec3(0.08,0.24,0.27) : vec3(0.007,0.047,0.059);
	vec3 flax = OUTPUT_IS_SRGB ? vec3(1.0,0.93,0.73) : vec3(1.0,0.85,0.49);
	if (finish == 0) {
		// Axial grain. The long, wavy spring lines run around the bevels
		// rather than drawing a second set of plank joints on the boards.
		vec2 chart = UV*vec2(2.1,0.27) + (fibre.rg-0.5)*vec2(0.12,0.05);
		vec4 oak = texture(grain, chart);
		float split = stroke(oak.g-0.51, 0.026, 0.019) * smoothstep(0.43,0.65,oak.b);
		dye *= 0.82 + 0.27*fibre.g + 0.31*(oak.r-0.38) - 0.18*split;
		rough = 0.57 + oak.g*0.21;
	} else if (finish == 1) {
		metal = 0.62;
		rough = 0.29 + 0.14*fibre.g;
		sheen = 0.51;
	} else if (finish == 2) {
		// Coloured glass: a wine-dark punt, a liquid line below the
		// shoulder and the lighter thin glass up at the throat.
		float rim = 1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
		float thin = smoothstep(0.48-aa.y, 0.50+aa.y, UV.y);
		dye *= 0.55 + 0.52*smoothstep(0.03,0.27,UV.y);
		dye = mix(dye, flax, 0.18*thin + 0.21*stroke(UV.y-0.49,0.009,aa.y));
		dye = mix(dye, flax, 0.32*rim*rim);
		rough = 0.16;
		sheen = 0.79;
	} else if (finish == 3) {
		// A pair of woven selvedges at the ends of the folded linen.
		float edge = min(UV.y, 1.0-UV.y);
		dye = mix(dye, indigo, 0.76*stroke(edge-0.094,0.023,aa.y));
		dye = mix(dye, braid, stroke(edge-0.15,0.014,aa.y));
		dye *= 0.90 + fibre.a*0.19;
	} else if (finish >= 5) {
		float edge = abs(UV.x-0.5);
		if (finish == 5) {
			// Narrow felled seams, with a gold thread between the gores.
			dye = mix(dye, indigo, 0.44*stroke(edge-0.48,0.022,aa.x));
			dye = mix(dye, braid, 0.84*stroke(edge-0.449,0.012,aa.x));
		} else {
			// A bound edge following the actual scallop. The nested lozenge
			// repeats on the little flying flags and on the medicine drape.
			float hem = finish == 7 ? UV.y : 1.0-UV.y;
			dye = mix(dye, indigo, stroke(hem-0.074,0.074,aa.y));
			dye = mix(dye, braid, stroke(hem-0.114,0.042,aa.y));
			float diamond = edge + abs(UV.y-0.49)*0.73;
			float width = max(aa.x, aa.y);
			dye = mix(dye, indigo, stroke(diamond,0.148,width));
			dye = mix(dye, braid, stroke(diamond,0.115,width));
			dye = mix(dye, flax, stroke(diamond,0.055,width));
		}
		dye *= 0.91 + 0.16*fibre.a + 0.12*(fibre.g-0.43);
		rough = 0.90;
	} else {
		dye *= 0.90 + 0.19*fibre.r;
	}
	ALBEDO = dye;
	METALLIC = metal;
	ROUGHNESS = rough;
	SPECULAR = sheen;
}

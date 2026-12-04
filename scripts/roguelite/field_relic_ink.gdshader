shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// One opaque surface. The same plate feeds the intact vessel, pieces of the
// lip, and flying currency. Tile numbers follow field_relic_paint.FIELDS.
uniform sampler2D pigment : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D orm : filter_linear_mipmap, repeat_disable;
uniform sampler2D engraving : hint_normal, filter_linear_mipmap, repeat_disable;
uniform vec4 seam_ink : source_color = vec4(0.97, 0.50, 0.24, 1.0);
uniform float hurt = 0.0;
uniform float shock = 0.0;
uniform float signature = 0.0;
uniform float crown_height = 1.2;
uniform bool airborne_soot = false;
varying vec3 rest;

float tooth(float t) { return 1.0 - 4.0 * abs(fract(t) - 0.5); }

void vertex() {
	rest = VERTEX;
	float k = shock * clamp(VERTEX.y / crown_height, 0.0, 1.0);
	VERTEX.xz += 0.035 * k * vec2(cos(signature), sin(signature));
	if (airborne_soot) {
		float puff = sin(11.7 * rest.x + rest.y * 4.6 + TIME) * cos(8.1 * rest.z - 0.7 * TIME);
		VERTEX *= 1.0 + 0.16 * puff;
	}
}

void fragment() {
	vec3 color = texture(pigment, UV).rgb * COLOR.rgb;
	vec3 packed_pbr = texture(orm, UV).rgb;
	NORMAL_MAP = texture(engraving, UV).rgb;
	NORMAL_MAP_DEPTH = 0.65;
	ROUGHNESS = packed_pbr.g;
	METALLIC = packed_pbr.b;
	AO = packed_pbr.r;
	ivec2 tile = ivec2(floor(UV * 4.0));
	int field = 4 * tile.y + tile.x;
	float beat = sin(TIME * 2.8 + signature + rest.y * 0.75);
	vec3 glow = vec3(0.0);
	if (field == 10 || field == 11) {
		// The ink follows the liquid itself, not a lamp above the vessel.
		float wave = sin(18.0 * length(rest.xz) - TIME * 4.5 + rest.y * 3.5);
		glow = color * (0.37 + 0.15 * beat + 0.10 * wave);
	} else if (field == 12 || field == 13) {
		glow = color * (0.51 + 0.17 * beat);
	} else if (field == 15) {
		float wake = pow(0.5 + 0.5 * sin(18.0 * rest.y + 13.0 * rest.x - 2.5 * TIME), 6.0);
		glow = vec3(0.045, 0.014, 0.12) * wake;
	} else if (field == 4) {
		glow = color * (0.07 + 0.025 * beat);
	}
	if (hurt > 0.001) {
		// Prop-local cylindrical coordinates carry the fracture across UV and
		// material boundaries. Short branches propagate from the blow line.
		float a = atan(rest.z, rest.x + 0.00001) / TAU + signature;
		float h = rest.y / crown_height;
		float shear = 0.09 * tooth(h * 2.1) + 0.027 * tooth(h * 7.2);
		float main_cut = abs(fract(a * 3.0 + shear + 0.5) - 0.5);
		float fork = abs(fract(a * 3.0 + shear + max(0.0, h - 0.40) * 1.17 + 0.5) - 0.5);
		float dist = min(main_cut, fork + 0.22 * smoothstep(0.63, 0.80, h));
		float reach = abs(h - (0.53 + 0.08 * sin(a * TAU * 2.0)));
		float extent = 1.0 - smoothstep(hurt * 0.54, hurt * 0.54 + 0.10, reach);
		float width = 0.004 + 0.015 * hurt;
		float aa = min(0.018, fwidth(dist)) + 0.0006;
		float edge = (1.0 - smoothstep(width, width + aa, dist)) * extent;
		float thread = (1.0 - smoothstep(width * 0.22, width * 0.43 + aa, dist)) * extent;
		color = mix(color, vec3(0.065, 0.035, 0.05), edge * 0.96);
		glow = glow * (1.0 - edge) + seam_ink.rgb * thread * (0.22 + 0.45 * hurt + shock);
	}
	if (airborne_soot) {
		// Gentle internal light and rolling curls; still opaque, without a
		// stack of sorted, overlapping transparency cards.
		float eddy = sin(23.0 * rest.y + 8.0 * rest.z + TIME) * cos(16.0 * rest.x - TIME);
		color = mix(color * 1.7, vec3(0.27, 0.20, 0.19), 0.32 + 0.13 * eddy);
		glow += vec3(0.25, 0.060, 0.018) * smoothstep(0.12, 0.36, -rest.y) * (0.59 + 0.23 * eddy);
	}
	ALBEDO = mix(color, seam_ink.rgb, shock * 0.27);
	EMISSION = glow + shock * seam_ink.rgb * 0.24;
}

shader_type spatial;
render_mode cull_disabled, vertex_lighting, diffuse_lambert_wrap, specular_disabled;
#include "woodwind.gdshaderinc"

// Opaque, two-sided botanical surfaces. UV = (signed width, growth), UV2 =
// (stem phase, bend in metres). The whole corolla inherits its stem tip's
// motion; no seam between the moving petals and the pollen cup.
varying flat float leaf;
varying float openness;

void vertex() {
	vec2 foot = MODEL_MATRIX[3].xz;
	float gust = wind_pressure(foot, TIME);
	float ripple = sin(TIME * 3.7 + 6.283185 * (UV2.x + INSTANCE_CUSTOM.a));
	vec2 axis = bend_axis(MODEL_MATRIX);
	float bend = UV2.y;
	VERTEX.xz += (axis * gust + vec2(-axis.y, axis.x) * ripple * 0.26) * bend;
	VERTEX.y -= 0.21 * gust * gust * bend;

	// Alpha labels the surface, never transparency: fixed pigment, a folded
	// leaf, a blade or a flower. Instance dye is sRGB like the vertex paint.
	leaf = step(0.2, COLOR.a) - step(0.5, COLOR.a);
	float dyed = step(0.2, COLOR.a);
	vec3 pigment = COLOR.rgb * mix(vec3(1.0), INSTANCE_CUSTOM.rgb, dyed);
	openness = smoothstep(0.0, 0.41, VERTEX.y);
	pigment *= mix(vec3(0.45, 0.54, 0.60), vec3(1.0), openness);
	if (!OUTPUT_IS_SRGB) {
		pigment = mix(pow((pigment + 0.055) / 1.055, vec3(2.4)), pigment / 12.92,
			lessThanEqual(pigment, vec3(0.04045)));
	}
	COLOR.rgb = pigment;
	ROUGHNESS = 0.91;
}

void fragment() {
	// Pale midrib, arching side veins and a fine rim; let subpixel detail
	// resolve into the body colour instead of shimmering across the square.
	vec3 paint = COLOR.rgb;
	if (leaf > 0.5) {
		float u = abs(UV.x);
		float rib = UV.y * 7.0 - u * (0.92 - 0.34 * u);
		float aa = fwidth(UV.x);
		float midrib = 1.0 - smoothstep(0.018, 0.055 + aa, u);
		float veins = (1.0 - smoothstep(0.015, 0.12, abs(fract(rib) - 0.5)))
			* (1.0 - smoothstep(0.19, 0.55, fwidth(rib)));
		float margin = smoothstep(0.82, 1.0, u);
		paint += vec3(0.19, 0.17, 0.035) * (midrib + margin * 0.52 + veins * 0.42)
			* (1.0 - smoothstep(0.15, 0.72, aa)) * openness;
	}
	ALBEDO = paint;
	AO = mix(0.43, 1.0, openness);
	ROUGHNESS = 0.91;
}

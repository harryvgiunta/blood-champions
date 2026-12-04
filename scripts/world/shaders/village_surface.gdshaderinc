// Two small palettes, not a town-sized mesh. A triangle selects one of the four
// maps bound for this draw (-1 = solid pigment). Use the original imported
// textures directly: no atlas seams, resampling or second copy of the mipmaps.
uniform sampler2D paint0 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D paint1 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D paint2 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D paint3 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
#ifdef VILLAGE_RELIEF
uniform sampler2D relief0 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief1 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief2 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief3 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_depth = 0.0;
#endif
uniform float blend_sharpness = 0.9;

varying flat int tile;
varying flat int charted;
varying vec3 projection;
varying vec3 weights;

void vertex() {
	tile = int(round(UV.x));
	charted = fract(UV.x) > 0.125 ? 1 : 0;
	weights = vec3(0.0);
	if (charted == 1) {
		// A physical chart, not the primitive's normalized atlas.
		// Translate the pattern per plot without sliding it across its seams.
		vec2 phase = fract(MODEL_MATRIX[3].xz * UV.y);
		projection = vec3(CUSTOM0.xy + phase, 0.0);
	} else if (tile >= 0) {
		projection = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz * UV.y * vec3(1.0, -1.0, 1.0);
		vec3 axes = abs(MODEL_NORMAL_MATRIX * NORMAL);
		weights = pow(axes, vec3(blend_sharpness));
		weights /= dot(weights, vec3(1.0));
#ifdef VILLAGE_RELIEF
		// Rounded relief retains the stock world-triplanar frame. Panels use
		// their actual mesh tangents, in which the metre charts were baked.
		mat3 to_local = inverse(MODEL_NORMAL_MATRIX);
		TANGENT = to_local * normalize(vec3(axes.y + axes.z, 0.0, -axes.x));
		BINORMAL = to_local * normalize(vec3(0.0, axes.x + axes.z, -axes.y));
#endif
	} else {
		projection = vec3(0.0);
	}
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92,
			lessThanEqual(COLOR.rgb, vec3(0.04045)));
	}
}

vec3 projected(sampler2D tex, vec3 dx, vec3 dy) {
	if (charted == 1) { return textureGrad(tex, projection.xy, dx.xy, dy.xy).rgb; }
	if (weights.z > 0.996) { return textureGrad(tex, projection.xy, dx.xy, dy.xy).rgb; }
	if (weights.y > 0.996) { return textureGrad(tex, projection.xz, dx.xz, dy.xz).rgb; }
	vec2 zy = vec2(-1.0, 1.0);
	if (weights.x > 0.996) { return textureGrad(tex, projection.zy * zy, dx.zy * zy, dy.zy * zy).rgb; }
	return textureGrad(tex, projection.xy, dx.xy, dy.xy).rgb * weights.z
		+ textureGrad(tex, projection.xz, dx.xz, dy.xz).rgb * weights.y
		+ textureGrad(tex, projection.zy * zy, dx.zy * zy, dy.zy * zy).rgb * weights.x;
}

vec3 sample_tile(sampler2D a, sampler2D b, sampler2D c, sampler2D d, vec3 dx, vec3 dy) {
	if (tile == 0) { return projected(a, dx, dy); }
	if (tile == 1) { return projected(b, dx, dy); }
	if (tile == 2) { return projected(c, dx, dy); }
	if (tile == 3) { return projected(d, dx, dy); }
	return vec3(1.0); // Solid pigment.
}

void fragment() {
	// Derivatives must be taken before divergent sampler or projection choices.
	vec3 dx = dFdx(projection), dy = dFdy(projection);
	ALBEDO = sample_tile(paint0, paint1, paint2, paint3, dx, dy) * COLOR.rgb;
	METALLIC = UV2.x;
	ROUGHNESS = UV2.y;
#ifdef VILLAGE_RELIEF
	NORMAL_MAP = sample_tile(relief0, relief1, relief2, relief3, dx, dy);
	NORMAL_MAP_DEPTH = normal_depth;
#endif
}

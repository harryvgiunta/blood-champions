shader_type spatial;
// The town uses the same tree meshes, atlas and gust as the forest. Here the
// folded lobes are underpainted with soft leaf clusters, not flat triangles.
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;
#include "woodwind.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D mottling : filter_linear_mipmap, repeat_enable;
uniform float wind_strength;
uniform float wind_speed;
varying flat float crown;
varying vec3 bough;
varying float lightness;

void vertex() {
	crown = step(1.5, UV2.x);
	bough = VERTEX;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float pressure = wind_pressure(world.xz, TIME);
	float rustle = sin(TIME * wind_speed * 2.4 + dot(world, vec3(-0.16, 0.32, 0.22)));
	VERTEX.xz += bend_axis(MODEL_MATRIX) * (pressure + 0.26 * rustle) * wind_strength * UV2.y;
	// Skyward lobes carry a warmer edge; the pockets below are cooler.
	lightness = smoothstep(-0.68, 0.96, NORMAL.y + 0.12 * rustle);
	NORMAL = normalize(NORMAL + vec3(0.0, 0.23, 0.0));
}

void fragment() {
	vec4 spray = texture(albedo_texture, UV);
	vec3 grain = texture(mottling, (bough.xz + bough.y * vec2(0.68, -0.54)) * 0.48).rgb;
	float patch = smoothstep(0.29, 0.64, grain.r * 0.66 + grain.b * 0.22 + spray.a * 0.22);
	vec3 pigment = mix(spray.rgb, vec3(0.85 + 0.31 * patch), crown) * COLOR.rgb;
	// Vary the hue as well as the value. Keep the atlas holes only on the
	// projecting leaf sprays, so the silhouette is lacy and the core is full.
	float outer = 0.28 * patch + 0.72 * lightness;
	ALBEDO = pigment * mix(vec3(0.50, 0.76, 1.02), vec3(1.18, 1.13, 0.73), outer);
	ALPHA = mix(spray.a, 1.0, crown) * COLOR.a;
	ALPHA_SCISSOR_THRESHOLD = 0.38;
	ROUGHNESS = 0.89;
	AO = 0.64 + 0.36 * outer;
	BACKLIGHT = ALBEDO * 0.19;
}

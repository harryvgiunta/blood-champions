shader_type spatial;
// Grass/flower/fern clumps. UV2 = (wind phase, wind weight). UV2.y rises toward
// the blade tip so the base stays planted. Camera-distance fade starts just
// before the MultiMesh visibility range ends, hiding the chunk cut.
//
// A clump is lit as a soft mound, not as boards: the card normal is bent toward
// the sky (`normal_up`), so every card of a tuft - front face or back - takes
// the same light as the ground under it. The lighter tips break up the soft
// mass without drawing a separate lighting pass per blade.
render_mode cull_disabled, vertex_lighting, diffuse_lambert_wrap, specular_disabled;
#include "woodwind.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.35;
uniform float wind_strength = 0.12;
uniform float wind_speed = 1.2;
uniform float wind_scale = 0.45;
uniform float fade_start = 58.0;
uniform float fade_end = 72.0;
uniform float base_shade : hint_range(0.0, 1.0) = 0.78;
uniform float normal_up : hint_range(0.0, 1.0) = 0.6;
uniform sampler2D ground_light : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform vec3 ground_light_region = vec3(0.0);

void vertex() {
	float phase = UV2.x;
	float weight = UV2.y;
	float t = TIME * wind_speed;
	vec2 origin = MODEL_MATRIX[3].xz;
	float gust = wind_pressure(origin, TIME);
	float flutter = sin(t * 3.1 + phase * 6.283185 + origin.x * wind_scale * 2.0);
	vec2 along = bend_axis(MODEL_MATRIX);
	float bend = max(0.0, weight - 0.05) * wind_strength;
	VERTEX.xz += (along * gust + vec2(-along.y, along.x) * flutter * 0.26) * bend;
	VERTEX.y -= 0.20 * bend * gust * gust;
	if (ground_light_region.z > 0.0) {
		vec2 uv = (origin - ground_light_region.xy) * ground_light_region.z;
		COLOR.rgb *= mix(textureLod(ground_light, uv, 0.0).r, 1.0, weight * 0.28);
	}
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), normal_up));
}

void fragment() {
	vec4 tex = texture(albedo_texture, UV);
	vec4 colour = tex * COLOR * tint;
	// Fragment VERTEX is view-space, so its length is camera distance.
	float distance_to_camera = length(VERTEX);
	float fade = 1.0 - smoothstep(fade_start, fade_end, distance_to_camera);
	float rise = smoothstep(0.0, 1.0, UV2.y);
	vec3 albedo = colour.rgb * mix(base_shade, 1.0, rise);
	ALBEDO = albedo;
	ALPHA = colour.a * fade;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
	ROUGHNESS = 0.9;
	SPECULAR = 0.08;
	AO = mix(0.80, 1.0, rise);
}

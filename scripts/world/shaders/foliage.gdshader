shader_type spatial;
// One instanced surface: the opaque folded canopy and cutout leaf sprays.
// Existing bush and litter cards keep their original atlas alpha and tint.
render_mode cull_disabled, vertex_lighting, diffuse_lambert_wrap, specular_disabled;
#include "woodwind.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.38;
uniform float wind_strength = 0.3;
uniform float wind_speed = 1.0;
uniform float wind_scale = 0.3;

varying flat float solid_plane;

void vertex() {
	solid_plane = step(1.5, UV2.x);
	// A broad travelling gust in world space. Sampling a continuous field, not
	// one random wave per card, keeps the fringe attached to its scaffold.
	vec2 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	float gust = wind_pressure(world, TIME);
	float rustle = sin(TIME * wind_speed * 2.3 + dot(world, vec2(-0.32, 0.52)) * wind_scale + VERTEX.y * 0.29);
	vec2 along = bend_axis(MODEL_MATRIX);
	VERTEX.xz += along * ((gust + 0.22 * rustle) * wind_strength * UV2.y);
}

void fragment() {
	vec4 tex = texture(albedo_texture, UV);
	// Pigment flecks on a plane, individual leaves at its edge. Value and hue
	// come from the species; shape and shadow come from the actual scene light.
	float brush = mix(0.96, 1.11 + 0.18 * tex.g, tex.a);
	ALBEDO = mix(tex.rgb, vec3(brush), solid_plane) * COLOR.rgb * tint.rgb;
	ALPHA = mix(tex.a, 1.0, solid_plane) * COLOR.a * tint.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
	ROUGHNESS = 0.9;
}

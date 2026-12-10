shader_type spatial;
render_mode depth_draw_opaque, cull_back, specular_disabled, shadows_disabled;
#include "res://scripts/vfx/vfx_fields.gdshaderinc"

// Immutable Blender tube: z=0 at the head, z=-1 at the tail. The CPU supplies
// at most sixteen centre-line samples, never camera-facing quad vertices.
uniform vec3 path_points[16];
uniform int path_count : hint_range(2, 16) = 2;
uniform float half_width : hint_range(0.01, 1.0) = 0.17;
uniform float tail_erosion : hint_range(0.0, 1.0) = 0.65;
uniform bool taper_trail = true;
varying vec2 trail_uv;

void vertex() {
	float u = clamp(1.0 + VERTEX.z, 0.0, 1.0);
	float station = u * float(path_count - 1);
	int i = min(int(floor(station)), path_count - 2);
	vec3 a = path_points[i];
	vec3 b = path_points[i + 1];
	vec3 tangent = b - a;
	float span = length(tangent);
	tangent = span > 0.00001 ? tangent / span : vec3(0,0,-1);
	vec3 reference = abs(tangent.y) > 0.95 ? vec3(1,0,0) : vec3(0,1,0);
	vec3 across = normalize(cross(tangent, reference));
	vec3 up = normalize(cross(across, tangent));
	float taper = taper_trail ? pow(smoothstep(0.0, 0.88, u), 0.7) : 1.0;
	vec3 centre = mix(a, b, fract(station));
	if (u >= 0.99999) { centre = path_points[path_count - 1]; }
	vec2 section = VERTEX.xy * half_width * taper;
	VERTEX = centre + across * section.x + up * section.y;
	NORMAL = normalize(across * NORMAL.x + up * NORMAL.y - tangent * NORMAL.z);
	trail_uv = vec2(UV.x, u);
}
void fragment() {
	vec2 flow = vec2(trail_uv.x * 2.0, trail_uv.y * 6.0) * noise_scale + TIME * uv_speed;
	vec3 noise = texture(noise_texture, flow).rgb;
	float energy = smoothstep(0.28, 0.82, noise.g * 0.55 + noise.r * 0.45);
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.0);
	float tail = (1.0 - smoothstep(0.0, 0.42, trail_uv.y)) * tail_erosion;
	// The leading sixty percent remains connected; only the spent tail frays.
	float mask = max(noise.b, smoothstep(0.22, 0.42, trail_uv.y));
	ALPHA = vfx_cut(mask, max(dissolve_progress, tail));
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALBEDO = mix(edge_color.rgb, mid_color.rgb, energy) * 0.12;
	EMISSION = (vfx_ramp(energy * 0.83 + trail_uv.y * 0.12) + mid_color.rgb * rim * 0.75) * energy_strength;
	ROUGHNESS = 1.0;
}

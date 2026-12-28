shader_type spatial;
render_mode depth_draw_opaque, cull_back, specular_disabled, shadows_disabled;
#include "res://scripts/vfx/vfx_fields.gdshaderinc"

uniform float inner_radius : hint_range(0.0, 1.0) = 0.77;
uniform float outer_radius : hint_range(0.1, 2.0) = 1.01;
uniform float radius_scale = 1.0;
uniform float distortion : hint_range(0.0, 0.12) = 0.018;
uniform float sector_half = -1.0;
uniform bool ground_stamp = false;
varying vec3 ground_point;

void vertex() { ground_point = VERTEX; }
void fragment() {
	float radius = length(ground_point.xz) / radius_scale;
	float angle = atan(ground_point.x, -ground_point.z);
	float ang_tile = max(1.0, round(noise_scale));
	vec2 ring_uv = vec2((angle / TAU + 0.5) * ang_tile, radius * noise_scale);
	vec3 field = texture(noise_texture, ring_uv + TIME * uv_speed).rgb;
	float ripple = (field.g - 0.5) * distortion;
	float radial = min(radius - inner_radius + ripple, outer_radius - radius - abs(ripple));
	float aa = max(fwidth(radial), 0.002);
	float ring = smoothstep(-aa, aa, radial);
	float mask = field.r * 0.7 + field.b * 0.3;
	if (sector_half >= 0.0 && abs(angle) > sector_half) { discard; }
	ALPHA = ring * vfx_cut(mask, dissolve_progress);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	float heat = clamp(field.g * 0.72 + (1.0 - smoothstep(0.0, 0.055, radial)) * 0.24 + charge_progress * 0.1, 0.0, 1.0);
	ALBEDO = mix(edge_color.rgb, mid_color.rgb, field.r) * (ground_stamp ? 0.5 : 0.1);
	EMISSION = vfx_ramp(heat) * energy_strength * (ground_stamp ? 0.12 : 1.0);
	ROUGHNESS = 1.0;
}

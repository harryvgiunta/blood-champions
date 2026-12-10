shader_type spatial;
render_mode depth_draw_opaque, cull_back, specular_disabled, shadows_disabled;
#include "res://scripts/vfx/vfx_fields.gdshaderinc"

uniform float displacement : hint_range(0.0, 0.3) = 0.085;
uniform vec3 displacement_axes = vec3(1.0);
uniform vec3 noise_velocity = vec3(0.21, 0.8, -0.34);
uniform float fresnel_power : hint_range(0.5, 8.0) = 2.3;
uniform float rim_energy : hint_range(0.0, 3.0) = 1.15;
uniform bool particle_mode = false;
uniform bool particle_axis = false;
uniform float particle_width = 1.0;
uniform float spin = 0.0;
uniform float scale_punch : hint_range(0.0, 1.5) = 1.0;
uniform vec3 deformation = vec3(1.0);
uniform vec3 pivot_shift = vec3(0.0);
varying float particle_age;
varying float churn;

void vertex() {
	if (particle_axis) {
		VERTEX.xy *= particle_width;
		NORMAL = normalize(vec3(NORMAL.xy / particle_width, NORMAL.z));
		VERTEX = vec3(VERTEX.x, -VERTEX.z, VERTEX.y);
		NORMAL = vec3(NORMAL.x, -NORMAL.z, NORMAL.y);
	}
	float a = TIME * spin;
	mat2 rotation = mat2(vec2(cos(a), -sin(a)), vec2(sin(a), cos(a)));
	VERTEX.xz = rotation * VERTEX.xz;
	NORMAL.xz = rotation * NORMAL.xz;
	particle_age = particle_mode ? clamp(INSTANCE_CUSTOM.y, 0.0, 1.0) : 0.0;
	churn = 0.5;
	if (displacement > 0.0) {
		churn = vfx_noise3(VERTEX * noise_scale + TIME * noise_velocity);
		VERTEX += NORMAL * (churn * 2.0 - 0.72) * displacement * displacement_axes;
	}
	VERTEX = (VERTEX + pivot_shift) * deformation * scale_punch;
	NORMAL = normalize(NORMAL / max(deformation, vec3(0.001)));
}
void fragment() {
	vec2 flow = UV * noise_scale + TIME * uv_speed;
	float broad = texture(noise_texture, flow).r;
	float detail = texture(noise_texture, flow * 2.0 - TIME * uv_speed * 0.37).g;
	float mask = clamp(broad * 0.77 + detail * 0.23, 0.0, 1.0);
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), fresnel_power);
	float heat = clamp(mask * 1.17 + churn * 0.10 - rim * 0.27 + charge_progress * 0.06, 0.0, 1.0);
	float life_cut = particle_mode ? smoothstep(0.42, 1.0, particle_age) : 0.0;
	ALPHA = vfx_cut(mask, max(dissolve_progress, life_cut));
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALBEDO = mix(edge_color.rgb, mid_color.rgb, smoothstep(0.2, 0.65, heat)) * 0.14;
	EMISSION = (vfx_ramp(heat) + mid_color.rgb * rim * rim_energy) * energy_strength;
	ROUGHNESS = 0.86;
}

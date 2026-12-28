shader_type spatial;
render_mode depth_draw_opaque, cull_back, specular_disabled, shadows_disabled;
#include "res://scripts/vfx/vfx_fields.gdshaderinc"

uniform float displacement : hint_range(0.0, 0.3) = 0.085;
uniform float blob_boil : hint_range(0.0, 0.5) = 0.0;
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
varying vec3 local_pos;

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
	local_pos = VERTEX;
	churn = 0.5;
	if (blob_boil > 0.0) {
		vec3 sample_p = VERTEX * 2.25 + vec3(0.18 * TIME, -2.55 * TIME, -0.22 * TIME);
		float b1 = vfx_noise3(sample_p);
		float b2 = vfx_noise3(sample_p * 2.15 + vec3(3.7, -1.75 * TIME, -2.1));
		float boil = (b1 * 0.68 + b2 * 0.32) * 2.0 - 0.88;
		churn = clamp(b1 * 0.66 + b2 * 0.34, 0.0, 1.0);
		VERTEX += NORMAL * boil * blob_boil * displacement_axes;
		local_pos = VERTEX;
	} else if (displacement > 0.0) {
		churn = vfx_noise3(VERTEX * noise_scale + TIME * noise_velocity);
		VERTEX += NORMAL * (churn * 2.0 - 0.72) * displacement * displacement_axes;
	}
	VERTEX = (VERTEX + pivot_shift) * deformation * scale_punch;
	NORMAL = normalize(NORMAL / max(deformation, vec3(0.001)));
}
void fragment() {
	float life_cut = particle_mode ? smoothstep(0.42, 1.0, particle_age) : 0.0;
	float prog = max(dissolve_progress, life_cut);
	if (blob_boil > 0.0) {
		vec3 tp = local_pos * 2.55 + vec3(0.24 * TIME, -2.55 * TIME, -0.19 * TIME);
		float n1 = vfx_noise3(tp);
		float n2 = vfx_noise3(tp * 2.35 + vec3(2.3, -2.1 * TIME, -1.7));
		vec2 flow1 = vec2(local_pos.x * 0.92 + local_pos.z * 0.58, local_pos.y * 1.25 - TIME * 1.75);
		vec2 flow2 = vec2(local_pos.z * 1.55 - local_pos.x * 0.80, local_pos.y * 2.35 - TIME * 2.65);
		float tex1 = texture(noise_texture, flow1).r;
		float tex2 = texture(noise_texture, flow2 + vec2(tex1 - 0.5) * 0.38).g;
		float turb = clamp(n1 * 0.34 + n2 * 0.24 + tex1 * 0.24 + tex2 * 0.18, 0.0, 1.0);
		float vein = pow(clamp(tex1 * 0.55 + tex2 * 0.45, 0.0, 1.0), 1.35);
		float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
		float rim = pow(1.0 - ndv, 1.85);
		// Erode wispy outer rims first while keeping the hot churning core cohesive.
		float mask = clamp(turb * 0.78 + ndv * 0.26 - rim * 0.10, 0.0, 1.0);
		ALPHA = vfx_cut(mask, prog);
		ALPHA_SCISSOR_THRESHOLD = 0.5;
		// Rich fiery lava-vein shading: dark crimson outer lobes -> vibrant orange -> incandescent gold veins.
		float cool = smoothstep(0.46, 0.96, prog);
		float height_cool = smoothstep(0.25, 1.15, local_pos.y) * 0.20;
		float heat = clamp(0.16 + turb * 0.48 + vein * 0.34 + ndv * 0.24 - rim * 0.34 - height_cool - cool * 0.70, 0.0, 1.0);
		vec3 soot = mix(vec3(0.08, 0.025, 0.02), edge_color.rgb * 0.85, turb);
		vec3 deep_fire = mix(edge_color.rgb * 1.4, mid_color.rgb * 0.98, smoothstep(0.12, 0.50, heat));
		vec3 hot_vein = mix(mid_color.rgb * 1.15, mix(vec3(1.0, 0.86, 0.38), hot_color.rgb, 0.45), smoothstep(0.56, 0.92, heat));
		vec3 fire = mix(deep_fire, hot_vein, smoothstep(0.44, 0.86, heat));
		float lit = smoothstep(0.06, 0.32, heat);
		float hdr_boost = 0.88 + 0.65 * smoothstep(0.62, 0.96, heat);
		ALBEDO = mix(soot, mid_color.rgb * 0.30, lit);
		EMISSION = mix(soot * 0.16, fire * hdr_boost * energy_strength, lit);
		ROUGHNESS = 0.90;
	} else {
		vec2 flow = UV * noise_scale + TIME * uv_speed;
		float broad = texture(noise_texture, flow).r;
		float detail = texture(noise_texture, flow * 2.0 - TIME * uv_speed * 0.37).g;
		float mask = clamp(broad * 0.77 + detail * 0.23, 0.0, 1.0);
		float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), fresnel_power);
		float heat = clamp(mask * 1.17 + churn * 0.10 - rim * 0.27 + charge_progress * 0.06, 0.0, 1.0);
		ALPHA = vfx_cut(mask, prog);
		ALPHA_SCISSOR_THRESHOLD = 0.5;
		ALBEDO = mix(edge_color.rgb, mid_color.rgb, smoothstep(0.2, 0.65, heat)) * 0.14;
		EMISSION = (vfx_ramp(heat) + mid_color.rgb * rim * rim_energy) * energy_strength;
		ROUGHNESS = 0.86;
	}
}

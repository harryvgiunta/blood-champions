shader_type spatial;
render_mode depth_draw_opaque, cull_back, specular_disabled, shadows_disabled, fog_disabled;

// Actor-owned overlay over shared geometry; no transform or alpha tween.
// The owner restores the prior overlay at the paid hit's 0.05-second deadline.
uniform float hdr_energy : hint_range(2.5, 4.0) = 3.4;
uniform float surface_lift : hint_range(0.0, 0.03) = 0.003;
uniform float scale_punch : hint_range(1.0, 1.1) = 1.0;
void vertex() { VERTEX = VERTEX * scale_punch + NORMAL * surface_lift; }
void fragment() {
	ALBEDO = vec3(0.0);
	EMISSION = vec3(hdr_energy);
	ROUGHNESS = 1.0;
}

shader_type spatial;
// Blood tint drawn on the exact worn armor/body geometry via next_pass.
// No vertex offset and no detached decal mesh, so nothing can float or feather
// past a garment's silhouette. The base pass keeps its own normal and specular
// shading; this pass only washes the lit surface toward deep arterial crimson.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled;

uniform vec4 tint_color : source_color = vec4(0.38, 0.014, 0.014, 1.0);
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float max_opacity : hint_range(0.0, 1.0) = 0.44;

void fragment() {
	ALBEDO = tint_color.rgb;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	ALPHA = clamp(amount, 0.0, 1.0) * max_opacity;
}

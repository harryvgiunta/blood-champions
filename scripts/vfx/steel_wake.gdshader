shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform vec4 wash : source_color = vec4(0.38, 0.54, 0.59, 1.0);
uniform vec4 edge : source_color = vec4(0.87, 0.95, 0.98, 1.0);
uniform float charge = 0.0;
uniform float strength = 0.8;
uniform float contact = 0.0;

void fragment() {
	// Across the actual blade, then along the path it has already taken.
	float x = UV.x;
	float u = UV.y;
	float rim = 1.0 - smoothstep(0.028, 0.105, abs(x - 0.90));
	float seam = 1.0 - smoothstep(0.012, 0.058, abs(x - (0.47 + 0.13 * u)));
	float veil = smoothstep(0.0, 0.55, x) * (1.0 - smoothstep(0.84, 1.0, x));
	float line = max(rim, charge * 0.72 * seam);
	float body = veil * mix(0.21, 0.58, charge);
	float life = smoothstep(0.0, 0.65, u);
	ALBEDO = mix(wash.rgb, edge.rgb, line) * (1.0 + line * (0.20 + charge * 0.65 + contact));
	ALPHA = life * strength * max(body, line * (0.80 + 0.20 * contact));
}

shader_type spatial;
// The streams are separated geometry. UV.y = time of fall, not height:
// lines accelerate downhill with the parabolic trajectory of the sheet.
render_mode cull_disabled, unshaded, blend_mix, depth_draw_never, shadows_disabled;
uniform sampler2D current : repeat_enable, filter_linear_mipmap;
uniform vec3 pool : source_color = vec3(0.07, 0.52, 0.61);
uniform vec3 water : source_color = vec3(0.31, 0.85, 0.90);
uniform vec3 spume : source_color = vec3(0.96, 1.0, 1.0);

void fragment() {
	float age = UV.y;
	float flow = age - TIME * 0.46;
	vec2 p = vec2(UV.x * UV2.x, flow) + UV2.y;
	vec3 ribbons = texture(current, p * vec2(0.48, 0.38)).rgb;
	vec3 streaks = texture(current, p * vec2(1.33, 1.11) + ribbons.rg * 0.08).rgb;
	float edge = abs(2.0 * UV.x - 1.0);
	float froth = smoothstep(0.45, 0.83, 0.5 * ribbons.r + 0.4 * streaks.b + 0.31 * edge);
	froth += smoothstep(0.67, 0.96, age + 0.12 * ribbons.b);
	vec3 ice = mix(pool, water, 0.34 + 0.48 * ribbons.g);
	ALBEDO = mix(ice, spume, min(froth + 0.11, 1.0));
	float body = 1.0 - smoothstep(0.71, 1.0, edge + (streaks.g - 0.42) * 0.32);
	ALPHA = body * smoothstep(0.0, 0.20, age) * (1.0 - smoothstep(0.84, 1.0, age));
}

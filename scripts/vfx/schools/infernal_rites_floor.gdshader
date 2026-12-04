shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, shadows_disabled;

// Only the committed warning/patch is painted. Both bands are inside the
// limit; the dark inner keyline keeps them legible against pale stone.
uniform bool sector = false;
uniform float half_arc = 0.44;
uniform float foot_slack = 0.05;
uniform bool tell = false;
uniform float strength = 1.0;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
varying vec2 p;

void vertex() { p = VERTEX.xz; }

void fragment() {
	float r = length(p);
	float angle = atan(p.x, -p.y + 0.000001);
	float edge = 1.0 - r;
	if (sector) {
		float wedge = sin(clamp(half_arc - abs(angle), -1.5708, 1.5708)) * r;
		edge = min(edge, max(foot_slack - r, wedge));
	}
	if (edge < 0.0) { discard; }
	float ripple = tell ? phase * 0.8 : TIME * 1.6;
	float mottling = 0.5 + 0.5 * sin(p.x * 14.0 + 2.2 * sin(p.y * 11.0 + ripple) + 1.4 * sin(19.0 * p.y + p.x * 9.0));
	float aa = clamp(fwidth(edge), 0.001, 0.023);
	float lip = 1.0 - smoothstep(0.014, 0.024 + aa, edge);
	float bank = 1.0 - smoothstep(0.038, 0.076 + aa, edge);
	if (tell) {
		// Pale dry sulphur dust on a thin charcoal backing; terrain shows
		// through the centre. No fire running over the warning.
		vec3 chalk = mix(vec3(0.60, 0.52, 0.35), vec3(0.82, 0.73, 0.48), phase);
		ALBEDO = mix(vec3(0.115, 0.077, 0.086), chalk, lip);
		ALPHA = strength * mix(0.07 + 0.04 * phase, 0.79, bank);
	} else {
		// Once burning, a dark-red bed and hotter rim persist under the
		// first falling grains. Neither smears fire across the escape side.
		vec3 rim = mix(vec3(0.93, 0.24, 0.059), vec3(1.0, 0.62, 0.17), mottling);
		ALBEDO = mix(vec3(0.28, 0.087, 0.062), rim, lip);
		EMISSION = rim * lip * 0.52;
		ALPHA = strength * mix(0.12 + 0.07 * mottling, 0.91, bank);
	}
}

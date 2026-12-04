shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, shadows_disabled;

// The only plane is the hazard limit. A thin inward band over a dusty wash
// leaves the rock visible. No painted floor at all under a burst or breath.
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
	float mottling = 0.5 + 0.5 * sin(p.x * 14.0 + 2.2 * sin(p.y * 11.0) + 1.4 * sin(19.0 * p.y + p.x * 9.0));
	float aa = clamp(fwidth(edge), 0.001, 0.016);
	float lip = 1.0 - smoothstep(0.012, 0.025 + aa, edge);
	float inset = 1.0 - smoothstep(0.035, 0.11, edge);
	vec3 scoria = vec3(0.28, 0.095, 0.064);
	vec3 brass = mix(vec3(0.78, 0.29, 0.10), vec3(0.97, 0.66, 0.18), phase * 0.68 + mottling * 0.32);
	ALBEDO = mix(scoria, brass, lip * 0.85 + inset * 0.15);
	float fill = tell ? 0.10 + 0.08 * phase : 0.045;
	float band = tell ? 0.89 : 0.52;
	ALPHA = strength * mix(fill * (0.8 + 0.2 * mottling) + 0.12 * inset, band, lip);
}

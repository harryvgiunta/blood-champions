shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_never, shadows_disabled;

// Metres in the locked ground frame; -Z is downrange. Each shape is one
// tight two-triangle canvas, with no depth read, screen copy or second pass.
uniform vec2 extent = vec2(1.0);
uniform float centre_z = 0.0;
uniform float radius = 1.0;
uniform bool sector = false;
uniform vec2 side_normal = vec2(0.9063, 0.4226);
uniform bool lane = false;
uniform bool tell = false;
uniform float strength = 1.0;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
varying vec2 p;

void vertex() { p = VERTEX.xz * extent + vec2(0.0, centre_z); }

void fragment() {
	float edge;
	float advance;
	if (lane) {
		vec2 inside = extent - abs(p);
		edge = min(inside.x, inside.y);
		advance = extent.y - p.y;
	} else {
		advance = length(p);
		edge = radius - advance;
		if (sector) {
			float side = -dot(vec2(abs(p.x), p.y), side_normal);
			edge = min(edge, max(0.35 - advance, side));
		}
	}
	float aa = clamp(fwidth(edge), 0.008, 0.10);
	if (edge < 0.0) { discard; }
	// A light cut with a dark inner bank survives both black grout and pale
	// rubble. Widen in the grazing direction without painting outside the hit.
	float lip = 1.0 - smoothstep(0.11, 0.13 + aa, edge);
	float bank = 1.0 - smoothstep(0.23, 0.26 + aa, edge);
	if (tell) {
		// The outline is there from frame one. Only the thinner chalk stroke
		// travels, towards the limit, so the growing cue never implies safety.
		float span = lane ? 2.0 * extent.y : radius;
		float travel = abs(advance - span * mix(0.11, 0.97, phase));
		float stroke = (1.0 - smoothstep(0.055, 0.095 + aa, travel)) * (1.0 - bank);
		vec3 chalk = mix(vec3(0.88, 0.70, 0.39), vec3(1.0, 0.93, 0.68), phase);
		ALBEDO = mix(vec3(0.12, 0.065, 0.078), chalk, lip + stroke * 0.71);
		ALPHA = strength * mix(0.19, 0.96, max(bank, 0.60 * stroke));
	} else {
		// A fixed bed of dark clinker islands split by incandescent seams.
		// Their heat shifts, not their footprint; the bed remains live at rest.
		vec2 skew = vec2(p.x + p.y * 0.44, p.y - p.x * 0.56);
		float course = skew.x * 0.83 + 0.5;
		skew.y += 0.74 * abs(fract(course) - 0.5) + 0.44 * floor(course);
		vec2 joint = abs(fract(vec2(course, skew.y * 1.13) + 0.5) - 0.5);
		float seam = 1.0 - smoothstep(0.028, 0.075 + aa, min(joint.x, joint.y));
		float heat = abs(fract(TIME * 0.39 + skew.x * 0.32 + skew.y * 0.19) - 0.5) * 2.0;
		vec3 bed = mix(vec3(0.25, 0.067, 0.045), vec3(0.77, 0.30, 0.095), seam * (0.65 + 0.35 * heat));
		ALBEDO = mix(mix(bed, vec3(0.11, 0.05, 0.045), bank), vec3(0.99, 0.50, 0.16), lip);
		ALPHA = strength * mix(0.46 + 0.27 * seam, 0.96, bank);
	}
}

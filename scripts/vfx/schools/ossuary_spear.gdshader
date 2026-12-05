shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Polished cortical bone over porous ochre marrow. Only transient signs
// have a phase; the complete point and its wake travel on the solved bolt.
uniform vec4 shell : source_color = vec4(0.79, 0.72, 0.57, 1.0);
uniform vec4 edge : source_color = vec4(0.99, 0.92, 0.75, 1.0);
uniform vec4 hollow : source_color = vec4(0.24, 0.19, 0.16, 1.0);
uniform vec4 amber : source_color = vec4(1.0, 0.58, 0.15, 1.0);
uniform float tip_y = 2.12;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform int beat = 0; // flight, gather, release, contact, burst
varying vec3 rest;
varying float shade;

vec2 turn(vec2 v, float a) {
	float c = cos(a), s = sin(a);
	return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

// Bend about the tangent to a radial plane, rather than billboard to the eye.
vec3 hinge(vec3 v, vec2 radial, float angle) {
	float r = dot(v.xz, radial);
	vec2 tilted = turn(vec2(r, v.y), angle);
	return vec3(v.x + radial.x * (tilted.x - r), tilted.y, v.z + radial.y * (tilted.x - r));
}

void vertex() {
	rest = VERTEX;
	shade = smoothstep(-0.1, 0.85, -NORMAL.y) * 0.65 + smoothstep(0.1, 0.96, -NORMAL.z) * 0.28;
	float p = clamp(phase, 0.0, 1.0);
	float u = clamp(rest.y / tip_y, 0.0, 1.0);
	float a = TAU * UV2.y;
	vec2 out_dir = vec2(cos(a), sin(a));
	if (beat == 0) {
		// No phase, TIME or spawn tween. Even a short echo has a sharp point
		// at its parent and a continuous wake entirely behind it.
		VERTEX.y -= tip_y;
	} else if (beat == 1) {
		// Wind the same leaves into the staff head, radially at first, then
		// tighten about the nock. Don't put a second spear out in front of it.
		float pull = smoothstep(0.02, 0.72, p);
		float cinch = smoothstep(0.63, 1.0, p);
		float twist = (1.0 - u) * (1.45 - 1.22 * pull);
		float width = 0.32 + 0.86 * pull - 0.50 * cinch;
		float lengthwise = 0.085 + 0.17 * pull;
		VERTEX.xz = turn(rest.xz, twist) * width;
		VERTEX.y = (rest.y - tip_y) * lengthwise + 0.13 * pull;
		NORMAL.xz = turn(NORMAL.xz, twist);
		NORMAL.y *= width / lengthwise;
	} else if (beat == 2) {
		// The two sides of the husk spring away; the root lets go last.
		float sweep = smoothstep(0.0, 0.65, p);
		// Cap UVs are planar, not longitudinal. Bend by rest distance so the
		// rim and its cap never part as the quill opens.
		float run = clamp((UV2.x - rest.y) * 2.8, 0.0, 1.0);
		float bend = sweep * (0.48 + 0.91 * run);
		VERTEX.y -= UV2.x;
		VERTEX = hinge(VERTEX, out_dir, bend);
		NORMAL = hinge(NORMAL, out_dir, bend);
		VERTEX *= 1.0 - smoothstep(0.40, 0.94, p);
		VERTEX.y += UV2.x - 0.13 * sweep;
	} else if (beat == 3) {
		// One hooked sliver rolls off the entry face. No shaft, deceleration,
		// fissures or debris on a continuing pierce (or bounce).
		float flick = smoothstep(0.0, 0.58, p);
		VERTEX.yz = -VERTEX.yz;
		NORMAL.yz = -NORMAL.yz;
		out_dir.y = -out_dir.y;
		VERTEX = hinge(VERTEX, out_dir, -0.93 * flick);
		NORMAL = hinge(NORMAL, out_dir, -0.93 * flick);
		VERTEX *= 0.62 * (1.0 - smoothstep(0.21, 0.65, p));
		VERTEX.xz += out_dir * 0.15 * flick;
		VERTEX.y += 0.025 + 0.10 * sin(PI * flick);
	} else if (COLOR.r > 0.5) {
		// Turn the real lancet back from the surface. The near leaf keeps
		// its tip on the receipt while the shavings open root-to-end.
		bool shaving = COLOR.g > 0.5;
		float seat = tip_y - UV2.x;
		float run = clamp((UV2.x - rest.y) * 1.46, 0.0, 1.0);
		float roll = smoothstep(0.02, 0.58, p - (shaving ? 0.17 * run : 0.0));
		float bend = -roll * (shaving ? 0.76 + 0.69 * run : 0.61);
		out_dir.y = -out_dir.y;
		VERTEX.yz = -vec2(rest.y - UV2.x, rest.z);
		NORMAL.yz = -NORMAL.yz;
		VERTEX = hinge(VERTEX, out_dir, bend);
		NORMAL = hinge(NORMAL, out_dir, bend);
		float remnant = 1.0 - smoothstep(shaving ? 0.49 : 0.23, shaving ? 0.93 : 0.68, p);
		VERTEX *= remnant;
		VERTEX.y += seat * (1.0 - 0.80 * roll);
	} else if (COLOR.g > 0.5) {
		// Forks open along the struck face, then close back toward the chip.
		float spread = smoothstep(0.02 + UV2.x, 0.46 + UV2.x, p) * (1.0 - smoothstep(0.69, 1.0, p));
		VERTEX *= spread;
	} else {
		float t = smoothstep(0.18 + 0.16 * UV2.x, 0.97, p);
		float chalk = smoothstep(0.0, 0.18, t) * (1.0 - smoothstep(0.50, 1.0, t));
		VERTEX *= chalk;
		VERTEX.xz += out_dir * (0.12 + (0.21 + 0.20 * UV2.x) * t);
		VERTEX.y += 0.025 + (0.14 + 0.09 * UV2.x) * sin(PI * t);
	}
	NORMAL = normalize(NORMAL);
}

void fragment() {
	float p = clamp(phase, 0.0, 1.0);
	float along = clamp(rest.y / tip_y, 0.0, 1.0);
	// A brief glint walks up the loaded arris. In flight the forward lip
	// stays pale; ochre at the trailing seams separates the five leaves.
	float pulse = 1.0 - smoothstep(0.04, 0.24, abs(along - p));
	float charge = beat == 0 ? 0.29 + 0.42 * along : (beat == 1 ? pulse : 1.0 - smoothstep(0.13, 0.75, p));
	float heel = (1.0 - smoothstep(0.01, 0.20, UV.x)) * (1.0 - COLOR.b);
	float recess = clamp(heel * 0.63 + shade * 0.49, 0.0, 1.0);
	float stripe = dot(rest.xz, vec2(81.0, 49.0)) + 1.8 * sin(8.0 * rest.y);
	float grain = sin(stripe) * (1.0 - smoothstep(0.60, 2.8, fwidth(stripe)));
	float seam = 1.0 - smoothstep(0.02, 0.14, abs(UV.y - 0.25 - 0.045 * sin(PI * UV.x)));
	float polish = max(COLOR.b, max(seam, 0.60 * COLOR.g));
	float lit = charge * (0.68 * seam + 0.23 * heel);
	vec3 bone = mix(shell.rgb, edge.rgb, polish * 0.80);
	ALBEDO = mix(mix(bone, hollow.rgb, recess), amber.rgb, 0.45 * lit) * (1.0 + 0.038 * grain);
	ROUGHNESS = mix(0.58, 0.29, polish) + 0.11 * recess;
	SPECULAR = 0.44;
	AO = 1.0 - 0.37 * recess;
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 3.0);
	EMISSION = bone * (0.055 + 0.16 * rim) * (1.0 - recess) + amber.rgb * lit * 0.42;
	if (beat == 4 && COLOR.r < 0.5) {
		bool cut = COLOR.g > 0.5;
		float hot = 1.0 - smoothstep(0.21, 0.80, p);
		ALBEDO = mix(cut ? hollow.rgb : shell.rgb * 0.74, amber.rgb, hot * (cut ? 0.46 : 0.65));
		EMISSION = amber.rgb * hot * (cut ? 0.21 : 0.40);
		ROUGHNESS = 0.91;
	}
}

shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform int beat = 0; // FLIGHT, GATHER, RELEASE, CONTACT, BURST
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 patina : source_color = vec4(0.16, 0.105, 0.095, 1.0);
uniform vec4 brass : source_color = vec4(0.78, 0.48, 0.19, 1.0);
uniform vec4 gilt : source_color = vec4(1.0, 0.82, 0.43, 1.0);
uniform vec4 umbra : source_color = vec4(0.062, 0.095, 0.19, 1.0);
uniform vec4 lapis : source_color = vec4(0.28, 0.56, 0.91, 1.0);
uniform vec4 nacre : source_color = vec4(0.84, 0.96, 1.0, 1.0);

varying vec3 grain_normal;
varying float radial_station;
varying float dial_angle;

vec2 turn(vec2 v, float a) {
	float c = cos(a), s = sin(a);
	return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

void vertex() {
	vec3 rest = VERTEX;
	float p = clamp(phase, 0.0, 1.0);
	float spin = 0.0;
	radial_station = 0.0;
	dial_angle = UV2.x;
	if (beat == 0) {
		// Roll each train on its own arbor, not the projectile or the whole
		// mesh. The gold moon travels with the outer limb, not the pearl.
		spin = TIME * 2.05 * UV2.y;
		if (COLOR.g > 0.5 && COLOR.r < 0.5) {
			float lag = clamp((-rest.y - 0.43) * 0.42, 0.0, 1.0);
			spin += lag * (0.53 * sin(3.0 * TIME - 4.0 * lag) - 0.73);
		}
		dial_angle += TIME * 0.46;
	} else if (beat == 1) {
		float catch_up = smoothstep(0.03 + 0.14 * UV2.x, 0.89, p);
		if (COLOR.b > 0.5) {
			VERTEX *= 0.16 + 0.84 * smoothstep(0.06, 0.83, p);
			VERTEX.y += 0.18 * (1.0 - catch_up);
		} else {
			float loose = 1.0 - catch_up;
			// Bring the three pin-bearing lips in from different sides.
			VERTEX *= 0.70 + 0.52 * loose;
			VERTEX.xz += turn(vec2(0.19 * loose, 0.0), -TAU * UV2.x);
			VERTEX.y += UV2.y * 0.18 * loose;
			spin = loose * (0.85 + UV2.x) + 0.46 * p;
		}
		dial_angle += p;
	} else if (beat == 2) {
		// Take the wheel out of its inclination, slip two opposed sectors
		// past one another, then put the loose train back on its tilted axle.
		float slip = smoothstep(0.0, 0.84, p);
		VERTEX.yz = turn(VERTEX.yz, -0.78);
		NORMAL.yz = turn(NORMAL.yz, -0.78);
		float angle = UV2.y * (2.38 * slip + 0.4 * slip * slip);
		VERTEX.xz = turn(VERTEX.xz, angle) * (0.88 + 0.60 * slip);
		NORMAL.xz = turn(NORMAL.xz, angle);
		VERTEX.yz = turn(VERTEX.yz, 0.78 - 0.43 * slip);
		NORMAL.yz = turn(NORMAL.yz, 0.78 - 0.43 * slip);
		VERTEX *= 1.0 - smoothstep(0.65, 1.0, p);
		VERTEX.y += 0.21 * slip * UV2.y;
		dial_angle += slip;
	} else if (beat == 3) {
		float flick = smoothstep(0.0, 0.78, p);
		VERTEX *= 1.0 - smoothstep(0.24, 0.79, p);
		spin = 1.93 * flick;
		VERTEX.y += 0.16 * sin(PI * flick);
		VERTEX.xz += vec2(0.19, -0.09) * flick;
	} else {
		// The six meridians open hinge first: the tips lag in both angle and
		// extension. Their final positions are the authored unit-radius chart.
		radial_station = length(rest.xz);
		float lag = 0.13 * radial_station + 0.053 * UV2.y;
		float fan = smoothstep(0.0, 0.45, p - lag);
		spin = (1.0 - fan) * (0.27 + 1.03 * radial_station);
		VERTEX.xz *= 0.10 + 0.90 * fan;
		VERTEX.y *= 0.57 + 0.43 * fan;
		VERTEX.y += 0.062 * sin(PI * fan) * radial_station;
		dial_angle += 0.76 * p;
	}
	VERTEX.xz = turn(VERTEX.xz, spin);
	NORMAL.xz = turn(NORMAL.xz, spin);
	grain_normal = NORMAL;
}

void fragment() {
	float p = phase;
	// An opaque depth-writing shell with real open slots. Burn away the
	// inner leaves first instead of making six plates alpha-sort at dusk.
	if (beat == 4 && p > 0.66 + 0.30 * radial_station + 0.035 * UV2.x) {
		discard;
	}
	float edge = pow(1.0 - clamp(abs(dot(normalize(NORMAL), VIEW)), 0.0, 1.0), 2.15);
	vec3 n = normalize(grain_normal);
	if (COLOR.b > 0.5) {
		// Eclipse with a light-catching limb: the bevel goes blue around the
		// shadow even looking down either pole. Never a uniform emissive orb.
		float sky = dot(n, vec3(-0.82, 0.18, 0.54));
		float crescent = smoothstep(-0.12, 0.31, sky);
		float silver = clamp(smoothstep(0.32, 0.96, sky) + 0.90 * edge, 0.0, 1.0);
		vec3 shell = mix(mix(umbra.rgb, lapis.rgb, crescent), nacre.rgb, silver);
		ALBEDO = shell;
		EMISSION = shell * (0.32 + 0.84 * silver) + lapis.rgb * edge * 0.41;
		METALLIC = 0.23;
		ROUGHNESS = 0.21;
	} else if (COLOR.g > 0.5 && COLOR.r < 0.5) {
		// Back of the folded wake is midnight enamel; its bright leading fold
		// carries one travelling reflection rather than a repeated noise field.
		float lip = 1.0 - smoothstep(0.04, 0.32, abs(UV.y - 0.25));
		float wave = 0.5 + 0.5 * cos(TAU * (UV.x * 1.4 - dial_angle));
		float flash = lip * (0.46 + 0.54 * wave) * (1.0 - UV.x * 0.47);
		vec3 silk = mix(umbra.rgb, lapis.rgb, 0.19 + flash * 0.72);
		ALBEDO = silk;
		EMISSION = silk * 0.26 + nacre.rgb * (0.72 * flash + 0.16 * edge);
		ROUGHNESS = 0.39;
	} else if (COLOR.r > 0.5 && COLOR.g < 0.5) {
		float comet = 1.0 - smoothstep(0.0, 0.30, abs(radial_station - p * 1.67));
		ALBEDO = mix(lapis.rgb, nacre.rgb, comet);
		EMISSION = mix(lapis.rgb * 0.70, nacre.rgb * 1.30, comet);
		ROUGHNESS = 0.43;
	} else {
		// Hammered belly, gold ridge, dark hand-cut index marks on the scale.
		// fwidth retires tiny subdivisions before they shimmer at bow range.
		float arris = 1.0 - smoothstep(0.04, 0.24, abs(UV.y - 0.25));
		float divisions = UV.x * 13.0;
		float footprint = fwidth(divisions);
		float ix = abs(fract(divisions + 0.5) - 0.5);
		float notch = (1.0 - smoothstep(0.037, 0.075 + footprint * 0.5, ix)) * (1.0 - smoothstep(0.15, 0.60, footprint));
		notch *= smoothstep(0.28, 0.42, UV.y) * (1.0 - smoothstep(0.55, 0.66, UV.y)) * (1.0 - COLOR.g);
		float bank = clamp(0.50 + 0.46 * dot(n, vec3(0.34, 0.84, -0.42)), 0.0, 1.0);
		float gleam = pow(0.5 + 0.5 * cos(TAU * (UV.x - dial_angle)), 6.0);
		float polish = clamp(0.67 * arris + 0.47 * COLOR.g + 0.28 * edge, 0.0, 1.0);
		vec3 alloy = mix(mix(patina.rgb, brass.rgb, bank), gilt.rgb, polish);
		ALBEDO = mix(alloy, patina.rgb, 0.85 * notch);
		EMISSION = alloy * (0.27 + 0.30 * bank) * (1.0 - notch) + gilt.rgb * polish * (0.15 + 0.89 * gleam);
		METALLIC = 0.67;
		ROUGHNESS = 0.49 - 0.28 * polish;
	}
}

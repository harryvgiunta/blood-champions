shader_type spatial;
render_mode cull_back, depth_prepass_alpha, diffuse_burley, specular_schlick_ggx;

uniform float phase : hint_range(0.0, 1.0) = 0.0;
varying vec3 casting;
varying float ring_light;
varying float density;

// Bend a solid stave as a single plate about its tangential hinge. Rotate
// its normal by the identical angle; the cut face flashes as it tips out.
vec3 cant(vec3 v, vec2 radial, float angle) {
	float r = dot(v.xy, radial);
	float c = cos(angle);
	float s = sin(angle);
	return vec3(v.xy + radial * ((c - 1.0) * r - s * v.z), s * r + c * v.z);
}

void vertex() {
	casting = VERTEX;
	float t = clamp(phase, 0.0, 1.0);
	float part = UV2.x;
	vec2 radial = vec2(cos(UV2.y), sin(UV2.y));
	float strike = smoothstep(0.0, 0.115, t);
	float knock = sin(36.0 * t) * exp(-3.9 * t);
	ring_light = 0.0;
	density = 1.0 - smoothstep(0.68, 0.995, t);
	if (part > 2.5) {
		// The pressure shoulders pass through three dies in sequence. No
		// history buffer: even the farthest cut stays close to the nock.
		float row = part - 3.0;
		float age = max(0.0, t - 0.049 * row);
		float lift = smoothstep(0.0, 0.14, age);
		float beat = sin(27.0 * age) * exp(-3.7 * age) * lift;
		float gap = 0.013 + 0.009 * row;
		VERTEX.xy += radial * gap * (lift + beat);
		VERTEX.z += (0.032 + 0.024 * row) * (lift - beat);
		ring_light = max(0.0, beat);
		density = smoothstep(0.0, 0.06, age) * (1.0 - smoothstep(0.72 - 0.09 * row, 0.998 - 0.06 * row, t));
	} else if (part > 1.5) {
		// One blow, then recoil. Oppose the opening instead of drawing a
		// duplicate flying point out of the clapper.
		VERTEX.z += 0.040 * strike - 0.057 * knock;
		VERTEX.x += 0.022 * knock;
	} else if (part > 0.5) {
		float flank = cos(3.0 * UV2.y + 0.6);
		float tilt = strike * (0.30 + 0.09 * flank) + 0.32 * knock;
		vec3 heel = vec3(radial * 0.104, 0.11);
		VERTEX = heel + cant(VERTEX - heel, radial, tilt);
		NORMAL = cant(NORMAL, radial, tilt);
		VERTEX.xy += radial * (0.020 * strike + 0.014 * knock);
		VERTEX.z -= strike * (0.07 + flank * 0.018) + 0.026 * knock;
		ring_light = max(0.0, knock);
	}
}

void fragment() {
	// Original casting marks: broken diagonal file marks in the bronze;
	// oxidation nests against the unpolished heel, not on the cut land.
	float warm = smoothstep(0.055, 0.24, COLOR.r - COLOR.b);
	float edge = smoothstep(0.73, 0.93, COLOR.r);
	float stain = sin(dot(casting, vec3(29.0, 47.0, 15.0)))
		+ 0.64 * sin(dot(casting, vec3(-53.0, 25.0, 63.0)) + 1.7);
	float oxide = warm * (1.0 - edge) * smoothstep(0.50, 1.42, stain);
	float groove = dot(casting, vec3(140.0, -83.0, 221.0));
	float file = smoothstep(0.62, 0.99, sin(groove)) * (1.0 - smoothstep(0.6, 2.7, fwidth(groove)));
	vec3 ink = mix(COLOR.rgb, vec3(0.20, 0.42, 0.385), 0.73 * oxide);
	ink *= 1.0 - 0.11 * file * (1.0 - edge);
	vec3 metal = OUTPUT_IS_SRGB ? ink : pow(ink, vec3(2.2));
	ALBEDO = metal;
	METALLIC = mix(0.24, 0.71, warm * (1.0 - oxide));
	ROUGHNESS = mix(0.66, 0.34, warm) + 0.14 * oxide + 0.035 * file;
	EMISSION = metal * (0.11 + 0.44 * edge * ring_light);
	ALPHA = density;
}

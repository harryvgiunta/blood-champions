shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
#include "res://scripts/vfx/schools/sunbreak_flow.gdshaderinc"

uniform int part = 0;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform float clock_offset = 0.0;
uniform float wall_age = 0.0;
uniform vec4 slag : source_color = vec4(0.30, 0.095, 0.060, 1.0);
uniform vec4 copper : source_color = vec4(0.89, 0.31, 0.065, 1.0);
uniform vec4 gold : source_color = vec4(1.0, 0.65, 0.16, 1.0);
uniform vec4 white_hot : source_color = vec4(1.0, 0.95, 0.72, 1.0);

varying float metres;
varying float accent;
varying vec3 radial_view;
varying vec3 axis_view;

vec3 fire_color(float h) {
	vec3 c = mix(slag.rgb, copper.rgb, smoothstep(0.13, 0.46, h));
	c = mix(c, gold.rgb, smoothstep(0.45, 0.71, h));
	return mix(c, white_hot.rgb, smoothstep(0.70, 0.96, h));
}

void vertex() {
	metres = 0.0;
	accent = 0.0;
	radial_view = vec3(0.0);
	axis_view = normalize(MODELVIEW_MATRIX[1].xyz);
	if (part == 0) {
		float span = length(MODEL_MATRIX[1].xyz);
		metres = VERTEX.y * span;
		float nozzle = 1.0 - smoothstep(0.12, 0.45, metres);
		float tip = 1.0 - smoothstep(0.0, 0.34, span - metres);
		float wave = metres * 2.8 - burn_age * 7.0 + clock_offset;
		vec2 curl = vec2(sin(wave), cos(wave));
		vec2 spoke = VERTEX.xz;
		radial_view = normalize(MODELVIEW_MATRIX[0].xyz) * spoke.x
			+ normalize(MODELVIEW_MATRIX[2].xyz) * spoke.y;
		// Flatten one flank and let the thread wander between its anchors.
		// No lengthwise displacement: even the smallest solved sliver fits.
		float radius = (0.065 + 0.023 * heat_stroke(metres) + 0.012 * curl.x) * (1.0 - 0.93 * tip);
		radius *= 1.0 - 0.42 * nozzle;
		vec2 drift = curl * (0.027 * (1.0 - nozzle) * (1.0 - tip));
		VERTEX.xz = (drift + radius * spoke * vec2(1.0, 0.75 + 0.16 * curl.y))
			* mix(0.16, 1.0, smoothstep(0.0, 0.29, span));
		accent = max(nozzle, tip);
	} else if (part == 1) {
		float flare = smoothstep(0.0, 0.22, phase) * (1.0 - smoothstep(0.30, 0.92, phase));
		float draw = 1.0 - smoothstep(0.44, 1.0, phase);
		VERTEX.xz *= (0.71 + 0.48 * flare) * draw;
		VERTEX.y *= draw;
		accent = flare;
	} else {
		// Only the contact node carries this pool. Recontact starts with a
		// small coal again, not a bloom inferred from overall cast age.
		float soak = smoothstep(0.0, 0.32, wall_age);
		float lobe = smoothstep(0.16, 0.40, length(VERTEX.xz));
		vec2 down = -vec2(normalize(MODEL_MATRIX[0].xyz).y, normalize(MODEL_MATRIX[2].xyz).y);
		VERTEX.xz = VERTEX.xz * (0.64 + 0.36 * soak) + down * (0.065 * lobe * soak);
		accent = soak * (0.84 + 0.16 * sin(burn_age * 12.0 + clock_offset));
	}
}

void fragment() {
	float heat;
	if (part == 0) {
		// Shade across the projected section, not against a world light.
		// The rear face reads as a hot pin inside a copper rim even end-on.
		vec3 across = VIEW - axis_view * dot(axis_view, VIEW);
		float ridge = abs(dot(radial_view, across)) * inversesqrt(max(0.0001, dot(across, across)));
		float pin = 1.0 - smoothstep(0.15, 0.88, dot(radial_view, radial_view));
		ridge = max(smoothstep(0.37, 0.92, ridge), pin);
		heat = 0.28 + 0.40 * ridge + 0.28 * heat_stroke(metres) + 0.23 * accent * ridge;
	} else if (part == 1) {
		heat = 0.23 + 0.54 * UV.x + 0.21 * accent;
	} else {
		// The oxide rim is opaque against bright stone; the hot interior
		// stays legible in darkness without a light, alpha pass or glow.
		float pool = smoothstep(0.28 - 0.13 * accent, 0.89 - 0.30 * accent, UV.x);
		heat = 0.16 + 0.22 * UV.x + (0.35 + 0.30 * accent) * pool;
	}
	ALBEDO = fire_color(heat);
}

// Physical longitudinal metres, baseline transverse units. Both the dense
// front and the mixing layer follow the same advancing packet of hot gas.
uniform sampler2D flow_field : filter_linear_mipmap, repeat_enable;
uniform float burn_age = 0.0; // Per performed beam, never the shader's global clock.

// One compression front, measured from the socket, not from a percentage of
// the current wall distance. Turning onto a nearer wall cannot rewind it.
float release_front(float y) {
	float behind = 13.5 * burn_age - y;
	return smoothstep(-0.30, 0.0, behind) * (1.0 - smoothstep(0.02, 0.95, behind));
}

vec4 parcel(float y, float clock) {
	return textureLod(flow_field, vec2(y * 0.174 - clock * 0.39, y * 0.047 + 0.26), 1.0);
}

// X = reactive zone radius, YZ = local X/Z drift. Domain warping below is
// optical, never a lateral movement of the ray's socket or contact point.
vec3 stream_at(float y, float span, vec4 packet, float front) {
	float safe_span = max(span, 0.0001);
	float tip = smoothstep(0.0, min(0.82, safe_span * 0.38), span - y);
	// Converging lips, a sustained narrow throat, then the expansion fan.
	// These stations are in metres: a flush contact has no room for the fan.
	float fan = smoothstep(0.50, 1.78, y);
	float nozzle = mix(0.128, 0.069, smoothstep(0.0, 0.27, y));
	float taper = mix(1.0, 0.56, smoothstep(3.0, 16.0, y));
	float r = mix(nozzle, 0.278, fan) * taper;
	r *= (1.0 + fan * (0.19 * front + 0.32 * (packet.a - 0.5))) * tip;
	r *= sqrt(min(1.0, safe_span / 0.35));
	vec2 drift = (packet.rg - 0.5) * (0.61 * r * fan);
	return vec3(r, drift);
}

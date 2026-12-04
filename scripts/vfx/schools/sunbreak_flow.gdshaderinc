// Physical longitudinal metres, baseline transverse units. Both the dense
// front and the mixing layer follow the same advancing packet of hot gas.
uniform sampler2D flow_field : filter_linear_mipmap, repeat_enable;

vec4 parcel(float y, float clock) {
	return textureLod(flow_field, vec2(y * 0.174 - clock * 0.39, y * 0.047 + 0.26), 1.0);
}

// X = reactive zone radius, YZ = local X/Z drift. Domain warping below is
// optical, never a lateral movement of the ray's socket or contact point.
vec3 stream_at(float y, float span, vec4 packet) {
	float safe_span = max(span, 0.0001);
	float mouth = smoothstep(0.0, min(0.48, safe_span * 0.40), y);
	float tip = smoothstep(0.0, min(0.86, safe_span * 0.38), span - y);
	float taper = mix(1.0, 0.54, smoothstep(0.32, 16.0, y));
	float r = mix(0.042, 0.308, mouth) * taper * tip * (0.85 + 0.35 * packet.a);
	r *= sqrt(min(1.0, safe_span / 0.35));
	vec2 drift = (packet.rg - 0.5) * (0.81 * r * mouth);
	return vec3(r, drift);
}

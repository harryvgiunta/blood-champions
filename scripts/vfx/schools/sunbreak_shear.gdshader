shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, blend_mix;
#include "res://scripts/vfx/schools/sunbreak_flow.gdshaderinc"

// Integrate only inside the local solved envelope. This is coloured gas,
// not a screen-space refraction, glow pass or a camera-facing flame sprite.
uniform float clock_offset = 0.0;
uniform vec4 ash : source_color = vec4(0.215, 0.156, 0.178, 1.0);
uniform vec4 copper : source_color = vec4(0.94, 0.355, 0.095, 1.0);
uniform vec4 pollen : source_color = vec4(1.0, 0.795, 0.38, 1.0);
varying vec3 local_eye;
varying vec3 shell_pos;
varying float span;

void vertex() {
	span = length(MODEL_MATRIX[1].xyz);
	vec3 delta = CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz;
	vec3 x = MODEL_MATRIX[0].xyz;
	vec3 z = MODEL_MATRIX[2].xyz;
	local_eye = vec3(dot(delta, x) / max(dot(x, x), 0.00001),
		dot(delta, MODEL_MATRIX[1].xyz) / max(span, 0.00001),
		dot(delta, z) / max(dot(z, z), 0.00001));
	shell_pos = vec3(VERTEX.x, VERTEX.y * span, VERTEX.z);
}

void fragment() {
	// Use just the entry face (the exit face if the eye is inside the jet).
	bool inside = abs(local_eye.x) < 0.55 && abs(local_eye.z) < 0.55 && local_eye.y >= 0.0 && local_eye.y <= span;
	if (inside == FRONT_FACING) { discard; }
	vec3 dir = normalize(shell_pos - local_eye);
	vec3 inv = (2.0 * step(vec3(0.0), dir) - 1.0) / max(abs(dir), vec3(0.00001));
	vec3 t0 = (vec3(-0.55, 0.0, -0.55) - local_eye) * inv;
	vec3 t1 = (vec3(0.55, span, 0.55) - local_eye) * inv;
	vec3 enter = min(t0, t1);
	vec3 leave = max(t0, t1);
	float start = max(0.0, max(enter.x, max(enter.y, enter.z)));
	float finish = min(leave.x, min(leave.y, leave.z));
	// Stop at the opaque heart. On a long, parallel view the far mixing
	// layer must not be painted across the first luminous throat.
	float ds = clamp(finish - start, 0.0, 4.0) / 9.0;
	vec3 p = local_eye + dir * (start + 0.5 * ds);
	float clock = TIME + clock_offset;
	vec3 light_sum = vec3(0.0);
	float trans = 1.0;
	for (int i = 0; i < 9; i++) {
		vec4 packet = parcel(p.y, clock);
		vec3 stream = stream_at(p.y, span, packet);
		vec2 q = (p.xz - stream.yz) / max(0.002, stream.x);
		float radial = length(q);
		if (radial < 1.68) {
			// Read two nonparallel sections of advecting, clumped fBm. The
			// gas rolls across the line while fine material lags on its sides.
			vec2 lane = vec2(p.y * 0.163 - clock * 0.395, p.y * 0.029);
			vec4 billow = textureLod(flow_field, lane + p.xz * 0.72 + packet.gr * 0.28, 1.0);
			vec4 fringe = textureLod(flow_field, lane * 1.27 + vec2(p.z, -p.x) * 0.81 + billow.ag * 0.23, 1.2);
			float cover = 1.03 - radial + (billow.a - 0.5) * 0.92 + (fringe.g - 0.5) * 0.62;
			float fuel = smoothstep(-0.16, 0.31, cover);
			float heat = 0.47 + 0.31 * cover + (fringe.r - 0.50) * 0.53 + 0.17 * (packet.g - 0.5);
			heat += 0.10 * (1.0 - smoothstep(0.2, 2.4, p.y));
			vec3 ink = mix(ash.rgb, copper.rgb, smoothstep(0.16, 0.51, heat));
			ink = mix(ink, pollen.rgb, smoothstep(0.54, 0.92, heat));
			float absorb = 1.0 - exp(-ds * fuel * (3.0 + 2.1 * billow.g));
			light_sum += trans * absorb * ink;
			trans *= 1.0 - absorb;
			if (radial < 0.33 || trans < 0.055) { break; }
		}
		p += ds * dir;
	}
	ALBEDO = light_sum / max(0.001, 1.0 - trans);
	ALPHA = 1.0 - trans;
}

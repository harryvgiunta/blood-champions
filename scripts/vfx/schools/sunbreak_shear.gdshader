shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, blend_mix;
#include "res://scripts/vfx/schools/sunbreak_flow.gdshaderinc"

// Integrate only inside the local solved envelope. This is coloured gas,
// not a screen-space refraction, glow pass or a camera-facing flame sprite.
uniform float clock_offset = 0.0;
uniform sampler2D solid_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec4 ash : source_color = vec4(0.32, 0.35, 0.41, 1.0);
uniform vec4 copper : source_color = vec4(0.91, 0.295, 0.067, 1.0);
uniform vec4 amber : source_color = vec4(0.98, 0.59, 0.21, 1.0);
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
	// The entry face passing the depth test does not mean the whole interval
	// is visible. Clip it to solid geometry (including our own folded core).
	// One depth read at this very pixel; no displaced screen lookup or colour.
	float depth = textureLod(solid_depth, SCREEN_UV, 0.0).r;
	vec4 solid = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, mix(CLIP_SPACE_FAR, 1.0, depth), 1.0);
	float distance_to_solid = length(shell_pos - local_eye) * (solid.z / max(solid.w, 0.00001)) / min(VERTEX.z, -0.00001);
	finish = min(finish, distance_to_solid);
	if (finish <= start) { discard; }
	float ds = clamp(finish - start, 0.0, 4.0) / 9.0;
	vec3 p = local_eye + dir * (start + 0.5 * ds);
	float clock = burn_age + clock_offset;
	vec3 light_sum = vec3(0.0);
	float trans = 1.0;
	for (int i = 0; i < 9; i++) {
		vec4 packet = parcel(p.y, clock);
		float front = release_front(p.y);
		vec3 stream = stream_at(p.y, span, packet, front);
		vec2 q = (p.xz - stream.yz) / max(0.002, stream.x);
		float radial = length(q);
		if (radial < 1.70) {
			// Surrounding air is drawn into a slower, rolled flank. Refract
			// the *flow coordinates* across the shear, never the background.
			float fan = smoothstep(0.46, 1.72, p.y);
			float slip = smoothstep(0.38, 1.22, radial);
			vec2 lane = vec2(p.y * 0.193 - clock * 0.50 + burn_age * 0.13 * slip, p.y * 0.039);
			vec4 roll = textureLod(flow_field, lane + p.xz * 0.83 + packet.gr * 0.29, 1.0);
			vec2 bank = vec2(q.y, -q.x) * (roll.a - 0.5) * 0.48;
			vec4 tear = textureLod(flow_field, lane * 1.31 + bank + p.xz * 1.27 + roll.bg * 0.36, 1.2);
			vec2 rolled_q = q - (roll.rg - 0.5) * (0.88 * fan);
			float fold = length(rolled_q) + fan * ((tear.g - 0.5) * 0.72 + (roll.a - 0.5) * 0.67);
			float cover = 1.0 - smoothstep(0.53, 1.29 + 0.16 * front, fold);
			float entrain = smoothstep(0.19, 0.73, roll.g * 0.57 + tear.a * 0.43);
			float ridge = 1.0 - smoothstep(0.0, 0.32, abs(fold - (0.63 + 0.16 * (roll.r - 0.5))));
			float fuel = cover * mix(0.72, 0.39 + 1.12 * entrain + 0.52 * ridge, fan);
			float glow = clamp(0.29 + 0.39 * ridge + 0.30 * front - 0.32 * slip, 0.0, 1.0);
			vec3 ink = mix(copper.rgb, amber.rgb, glow);
			// Only broken wisps outside the reacting layer cool to slate.
			float vapor = smoothstep(0.93, 1.22, fold) * (1.0 - smoothstep(1.27, 1.62, fold));
			vapor *= smoothstep(0.55, 0.79, tear.r) * fan * (0.14 + 0.30 * entrain);
			float density = fuel * (1.72 + 1.12 * front) + vapor;
			ink = mix(ink, ash.rgb, vapor / max(density, 0.0001));
			float absorb = 1.0 - exp(-ds * density);
			light_sum += trans * absorb * ink;
			trans *= 1.0 - absorb;
			if (trans < 0.095) { break; }
		}
		p += ds * dir;
	}
	ALBEDO = light_sum / max(0.001, 1.0 - trans);
	// Oblique and down-axis sight lines retain a view into the brighter shaft.
	ALPHA = (1.0 - trans) * 0.76;
}

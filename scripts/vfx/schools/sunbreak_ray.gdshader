shader_type spatial;
render_mode cull_back, shadows_disabled, diffuse_burley, specular_schlick_ggx;
#include "res://scripts/vfx/schools/sunbreak_flow.gdshaderinc"

uniform int part = 0;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform float clock_offset = 0.0;
uniform vec4 crust : source_color = vec4(0.15, 0.107, 0.16, 1.0);
uniform vec4 oxide : source_color = vec4(0.51, 0.145, 0.078, 1.0);
uniform vec4 flame : source_color = vec4(0.97, 0.393, 0.075, 1.0);
uniform vec4 honey : source_color = vec4(1.0, 0.805, 0.38, 1.0);

varying vec3 rest;
varying vec3 gas_normal;
varying float pressure;

mat2 turn(float a) {
	return mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
}

vec3 flame_front(vec2 spoke, float y, float span, float clock) {
	vec4 packet = parcel(y, clock);
	vec3 stream = stream_at(y, span, packet);
	float roll = 2.9 * packet.a + 1.35 * packet.r;
	vec2 bank = turn(roll) * spoke;
	// Two folded tongues share a triangular throat. They shear away from
	// each other rather than inflating the entire circumference in unison.
	float wing = bank.x * bank.x * (0.60 + 0.36 * bank.x);
	float crease = bank.y * (1.0 - 4.0 * bank.x * bank.x);
	float radius = stream.x * (0.28 + 0.40 * wing + 0.12 * crease + 0.19 * packet.g);
	vec2 cross_section = stream.yz + radius * spoke;
	return vec3(cross_section.x, y, cross_section.y);
}

void vertex() {
	float clock = TIME + clock_offset;
	rest = VERTEX;
	gas_normal = vec3(0.0, 1.0, 0.0);
	pressure = 0.0;
	if (part == 0) {
		float span = length(MODEL_MATRIX[1].xyz);
		float y = VERTEX.y * span;
		vec2 spoke = VERTEX.xz;
		vec3 pos = flame_front(spoke, y, span, clock);
		vec3 across = flame_front(turn(0.055) * spoke, y, span, clock) - pos;
		vec3 along = flame_front(spoke, min(span, y + 0.016), span, clock) - pos;
		vec3 n = cross(along, across);
		n = dot(n, n) > 0.00000000001 ? normalize(n) : vec3(spoke.x, 0.0, spoke.y);
		float sx = max(length(MODEL_MATRIX[0].xyz), 0.001);
		mat3 axes = mat3(normalize(MODELVIEW_MATRIX[0].xyz),
			MODELVIEW_MATRIX[1].xyz / max(0.00001, span), normalize(MODELVIEW_MATRIX[2].xyz));
		gas_normal = axes * vec3(n.x / sx, n.y, n.z / sx);
		VERTEX.xz = pos.xz;
		rest = pos;
		pressure = parcel(y, clock).r;
	} else if (part == 1) {
		// The backwash squats and bulges, then gets sucked through the socket.
		float swell = smoothstep(0.0, 0.28, phase) - smoothstep(0.29, 0.82, phase);
		float draw = 1.0 - smoothstep(0.43, 1.0, phase);
		VERTEX.xz = turn(0.58 * phase) * VERTEX.xz * (0.68 + 0.46 * swell) * draw;
		NORMAL.xz = turn(0.58 * phase) * NORMAL.xz;
		VERTEX.y *= (1.10 - 0.33 * swell) * draw;
		pressure = swell;
	} else {
		pressure = sin(clock * 5.1 - UV2.x - rest.x * 5.0);
		if (UV2.y > 1.5) {
			// Project gravity onto the received surface, without inventing a
			// down direction for floors/ceilings. Never shed a world particle.
			vec2 down = -vec2(normalize(MODEL_MATRIX[0].xyz).y, normalize(MODEL_MATRIX[2].xyz).y);
			float feed = smoothstep(0.075, 0.35, length(rest.xz));
			VERTEX.xz += down * feed * (0.096 + 0.045 * pressure);
		} else if (UV2.y > 0.5) {
			VERTEX.y += 0.014 * UV.x * pressure;
		}
	}
}

void fragment() {
	float clock = TIME + clock_offset;
	float heat;
	if (part == 0) {
		NORMAL = normalize(gas_normal);
		vec2 lane = vec2(rest.y * 0.19 - clock * 0.47 + rest.x * 0.36,
			rest.z * 0.83 + rest.x * 0.36 + pressure * 0.47);
		vec4 flow = texture(flow_field, lane);
		float throat = 1.0 - smoothstep(0.32, 2.85, rest.y);
		heat = 0.64 + 0.38 * (flow.g - 0.46) + 0.28 * (pressure - 0.50) + 0.16 * throat;
	} else if (part == 1) {
		heat = 0.38 + 0.34 * UV.x + 0.13 * pressure;
	} else {
		// A cold purple-black exterior remains even when the weld is liquid.
		float island = sin(18.0 * rest.x + 1.2 * sin(21.0 * rest.z)) * cos(16.0 * rest.z);
		heat = UV2.y < 0.5 ? 0.055 + 0.13 * UV.x : 0.46 + 0.32 * UV.x + 0.22 * island;
		heat += 0.04 * pressure * min(UV2.y, 1.0);
	}
	vec3 ember = mix(crust.rgb, oxide.rgb, smoothstep(0.06, 0.39, heat));
	vec3 fire = mix(ember, flame.rgb, smoothstep(0.34, 0.66, heat));
	vec3 pigment = mix(fire, honey.rgb, smoothstep(0.65, 0.96, heat));
	ALBEDO = pigment * mix(0.72, 0.53, heat);
	EMISSION = pigment * smoothstep(0.16, 0.9, heat) * 0.63;
	ROUGHNESS = part == 2 ? mix(0.94, 0.57, heat) : 0.92;
	SPECULAR = part == 2 ? 0.32 : 0.07;
}

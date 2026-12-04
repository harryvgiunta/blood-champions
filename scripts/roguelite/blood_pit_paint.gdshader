shader_type spatial;
// All opaque pit art shares the same paint. UV >= 0 is woven cloth, with
// the hem's weight in V. Everything else is an unwrapped solid-colour facet.
render_mode cull_back, vertex_lighting, diffuse_lambert;

uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec4 worn_gold : source_color = vec4(0.87, 0.62, 0.34, 1.0);
uniform vec4 pale_ochre : source_color = vec4(0.9, 0.77, 0.54, 1.0);
varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
	if (UV.y > 0.0) {
		float weight = UV.y * UV.y;
		float wind = TIME * 1.65 + dot(VERTEX.xz, vec2(0.36, 0.27)) - UV.y * 2.5;
		VERTEX.xz += vec2(0.19, -0.12) * weight * (sin(wind) + 0.3 * sin(2.4 * wind));
	}
}

void fragment() {
	// An oblique projection: the broad graphite/ochre scumble continues
	// around the corners of each block without a triplanar texture stack.
	vec2 plaster = local_pos.xz + local_pos.y * vec2(0.41, 0.86);
	vec3 brush = texture(grain, plaster * vec2(0.11, 0.24)).rgb;
	vec3 pigment = COLOR.rgb;
	if (UV.x >= 0.0) {
		float edge = min(UV.x, 1.0 - UV.x);
		float diamond = abs(UV.x - 0.5) * 3.4 + abs(UV.y - 0.38) * 4.6;
		float seal = 1.0 - smoothstep(0.48, 0.54, diamond);
		float rim = 1.0 - smoothstep(0.033, 0.05, abs(edge - 0.11));
		pigment = mix(pigment, worn_gold.rgb, rim);
		pigment = mix(pigment, pale_ochre.rgb, seal * smoothstep(0.17, 0.24, diamond));
	}
	float stroke = smoothstep(0.33, 0.67, brush.r * 0.64 + brush.g * 0.36);
	ALBEDO = pigment * (0.77 + 0.36 * stroke + 0.10 * brush.b);
	ROUGHNESS = 0.89;
	SPECULAR = 0.19;
}

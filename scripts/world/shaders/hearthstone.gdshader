shader_type spatial;
render_mode vertex_lighting, diffuse_lambert, specular_disabled;

uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec4 joint : source_color = vec4(0.385, 0.371, 0.314, 1.0);
varying vec2 floor_xz;

void vertex() {
	floor_xz = VERTEX.xz;
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92,
			lessThanEqual(COLOR.rgb, vec3(0.04045)));
	}
	ROUGHNESS = 0.92;
}

void fragment() {
	// Lengthwise cleaving and little interrupted mineral seams. Each cut starts
	// afresh on the next stone; the dust and the lime bed cross the joins.
	vec4 earth = texture(grain, floor_xz * 0.28);
	vec4 cleft = texture(grain, UV * vec2(0.24, 0.94) + COLOR.rg + earth.rb * 0.09);
	float wash = smoothstep(0.33, 0.65, cleft.r * 0.73 + earth.g * 0.27);
	float vein = (1.0 - smoothstep(0.012, 0.049, abs(cleft.g-0.50))) * smoothstep(0.44, 0.61, earth.a);
	vec3 stone = COLOR.rgb * mix(vec3(0.78,0.81,0.82), vec3(1.07,1.045,0.99), wash);
	stone *= 1.0 + vein*0.10 + (cleft.a-0.5)*0.14;

	// A chipped roundover with shoulders of stone, rather than black lines
	// around tiles. fwidth keeps the bedding from breaking up on the far lip.
	vec2 side = abs(UV) - UV2;
	float corner = 0.035 + 0.035*earth.b;
	vec2 q = side + corner;
	float inset = corner - (length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0));
	inset += (cleft.b-0.5)*0.027;
	float aa = max(0.002, min(0.036, 0.5*fwidth(inset)));
	float face = smoothstep(0.009-aa, 0.009+aa, inset);
	float eased = smoothstep(0.013, 0.046, inset);
	stone *= mix(0.88, 1.0, eased);
	ALBEDO = mix(joint.rgb * (0.92 + 0.17*earth.r), stone, face);
	ROUGHNESS = 0.92;
}

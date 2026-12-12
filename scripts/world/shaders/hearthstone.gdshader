shader_type spatial;
// The masons' court. UV and UV2 are distances in metres on one wedge, while
// floor_xz joins the mineral grain across courses. No second floor or decals.
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform sampler2D rock : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D stone_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 joint : source_color = vec3(0.256, 0.241, 0.202);
varying vec2 floor_xz;

void vertex() {
	floor_xz = VERTEX.xz;
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92,
			lessThanEqual(COLOR.rgb, vec3(0.04045)));
	}
}

void fragment() {
	vec4 wash = texture(grain, floor_xz * 0.146);
	vec2 plane = floor_xz * 0.48 + 0.13 * wash.rb;
	vec3 veins = texture(rock, plane).rgb;
	vec2 pits = texture(stone_normal, plane).rg * 2.0 - 1.0;
	vec4 grit = texture(grain, floor_xz * 0.69);
	vec4 cleft = texture(grain, UV * vec2(0.36, 1.10) + COLOR.rg + wash.rb * 0.09);
	float vein = smoothstep(0.91, 0.99, 1.0 - abs(cleft.g - 0.48)) * smoothstep(0.46, 0.67, wash.a);
	vec3 stone = COLOR.rgb * mix(vec3(0.82, 0.89, 0.94), vec3(1.10, 1.04, 0.96), wash.g);
	stone *= (OUTPUT_IS_SRGB ? 0.56 + 0.84 * veins : 0.56 + 1.91 * veins);
	stone *= 1.0 + vec3(0.12, 0.106, 0.085) * vein;

	// Chipped shoulders descending into darker lime bedding. Filter the
	// chisel cuts and relief separately so distant courses don't sparkle.
	vec2 side = abs(UV) - UV2;
	float corner = 0.025 + 0.062 * wash.b;
	vec2 q = side + corner;
	float inset = corner - (length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0));
	inset += (cleft.b - 0.5) * 0.022 + (grit.a - 0.5) * 0.011;
	float aa = clamp(0.55 * fwidth(inset), 0.002, 0.048);
	float face = smoothstep(0.012 - aa, 0.012 + aa, inset);
	float shoulder = smoothstep(0.009, 0.044, inset);
	float near_detail = 1.0 - smoothstep(0.012, 0.050, aa);
	float aged = smoothstep(0.40, 0.78, grit.r * 0.43 + wash.b * 0.57);
	vec3 bed = mix(joint, vec3(0.21, 0.32, 0.14), aged);
	stone *= mix(0.72, 1.0, shoulder);
	stone = mix(bed * (0.82 + 0.32 * grit.g), stone, face);

	// Fired lozenges and narrow inlaid rails around the hearth. A single
	// face's metre coordinates drive both the metal and its inset lip.
	float kerb = step(0.25, COLOR.a) * (1.0 - step(0.75, COLOR.a));
	float fired = 1.0 - step(0.25, COLOR.a);
	float lozenge = abs(UV.x) * 0.56 + abs(UV.y);
	float metal = fired * (1.0 - smoothstep(0.008, 0.014 + aa, abs(lozenge - 0.071)));
	metal += kerb * (1.0 - smoothstep(0.008, 0.016 + aa, abs(abs(UV.y) - 0.089)));
	metal *= face * near_detail;
	stone = mix(stone, vec3(0.92, 0.62, 0.26) * (0.84 + 0.26 * grit.g), metal);

	// Heat-blackened centre and soft mineral staining against the gate feet.
	float hearth = smoothstep(0.82, 1.76, length(floor_xz) + wash.b * 0.12);
	float jamb = smoothstep(0.28, 0.98, length(vec2(abs(floor_xz.x) - 2.12, floor_xz.y + 8.0)));
	float contact = mix(0.52, 1.0, hearth * jamb);
	ALBEDO = stone * contact;
	ROUGHNESS = mix(0.95, mix(0.55, 0.82, grit.r), shoulder) - 0.28 * metal;
	METALLIC = 0.68 * metal;
	SPECULAR = 0.32;
	AO = contact * (0.5 + 0.5 * shoulder);

	// Reconstruct the bevel slope from its physical height in view space.
	// No per-block tangent discontinuity at the curved edge of the course.
	float relief = 0.009 * shoulder - metal * 0.0012;
	vec3 dx = dFdx(VERTEX), dy = dFdy(VERTEX);
	vec3 rx = cross(dy, NORMAL), ry = cross(NORMAL, dx);
	float det = dot(dx, rx);
	vec3 slope = (rx * dFdx(relief) + ry * dFdy(relief)) * (sign(det) / max(abs(det), 0.0000001));
	vec3 grain_normal = mat3(VIEW_MATRIX) * vec3(pits.x, 0.0, -pits.y);
	NORMAL = normalize(NORMAL - near_detail * slope + grain_normal * face * 0.86);
}

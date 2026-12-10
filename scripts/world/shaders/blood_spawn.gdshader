shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D hide_paint : source_color, filter_linear_mipmap, repeat_disable;
// Data, NOT a colour texture. Level zero only; never filter across rows/slices.
uniform sampler2D poses : filter_nearest, repeat_disable;
uniform mat4 mesh_to_body;
uniform mat3 normal_to_body;
uniform float hit_hdr_energy = 3.4;
uniform float hit_punch = 0.035;

// INSTANCE_CUSTOM = (clip ID + bounded hit tag, phase, sac/gait tag, compression).
// UV2 identifies a texel within ONE pose, independently of importer reindexing.
varying vec3 bind_position;
varying vec3 sac_state; // mask, armed, fuse heat
varying float hit_white;

vec3 offset_at(ivec2 pixel, int rows, int frame) {
	vec3 rgb = texelFetch(poses, pixel + ivec2(0, rows * frame), 0).rgb;
	return (rgb * 255.0 - 128.0) / 127.0;
}

void vertex() {
	int clip = int(floor(INSTANCE_CUSTOM.x));
	float tag_hit = fract(INSTANCE_CUSTOM.x);
	float hit = max(0.0, (tag_hit - 0.125) * 8.0);
	hit_white = step(0.0625, tag_hit);
	float p = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	int start = 0;
	int count = 8;
	bool looped = true;
	if (clip == 1) { start = 8; count = 16; }
	if (clip == 2) { start = 24; count = 12; looped = false; }
	if (clip == 3) { start = 36; count = 12; looped = false; }
	if (clip == 4) { start = 48; looped = false; }
	if (clip == 5) { start = 56; looped = false; }
	if (clip == 6) { start = 64; count = 16; looped = false; }

	float t = looped ? fract(p) * float(count) : p * float(count - 1);
	// Pose 30 is open, 31 makes contact at the authoritative 60% beat.
	if (clip == 2) {
		t = p < 0.6 ? p * (7.0 / 0.6) : 7.0 + (p - 0.6) * 10.0;
	}
	int a = min(int(floor(t)), count - 1);
	int b = looped ? (a + 1) % count : min(a + 1, count - 1);
	ivec2 extent = textureSize(poses, 0) / ivec2(1, 80);
	ivec2 pixel = clamp(ivec2(UV2 * vec2(extent)), ivec2(0), extent - ivec2(1));
	vec3 delta = mix(offset_at(pixel, extent.y, start + a),
			offset_at(pixel, extent.y, start + b), fract(t));
	float tag = INSTANCE_CUSTOM.z;
	float armed = step(0.5, tag);
	// Normally tag is exactly 0 or 1. On an attack its interior band can
	// identify the last visible chase pose. Settle the feet before release;
	// the strike clock never waits for a transition or samples a blended ID.
	if (tag > 0.0 && tag < 1.0 && p < 0.18) {
		float gait = fract((tag - (0.125 + 0.5 * armed)) * 4.0) * 16.0;
		int foot = int(floor(gait));
		vec3 source = mix(offset_at(pixel, extent.y, 8 + foot),
				offset_at(pixel, extent.y, 8 + (foot + 1) % 16), fract(gait));
		delta = mix(source, delta, smoothstep(0.0, 0.18, p));
	}
	bind_position = (mesh_to_body * vec4(VERTEX, 1.0)).xyz;
	float squash = INSTANCE_CUSTOM.w;
	vec3 shape = vec3(1.0 + 0.14 * squash, 1.0 - 0.34 * squash, 1.0 + 0.14 * squash);
	// After VAT deformation, never on the physics root or the whole batch.
	shape *= 1.0 + hit_punch * hit * hit;
	VERTEX = (bind_position + delta) * shape;
	NORMAL = normalize((normal_to_body * NORMAL) / shape);
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92,
				lessThanEqual(COLOR.rgb, vec3(0.04045)));
	}
	sac_state = vec3(1.0 - COLOR.a, armed, clip == 3 ? p : 0.0);
}

void fragment() {
	vec3 paint = texture(hide_paint, UV).rgb;
	vec3 skin = COLOR.rgb * paint;
	float sac = smoothstep(0.12, 0.88, sac_state.x);
	float armed = sac_state.y;
	float heat = sac_state.z;
	// The actual posed triangle steers the highlight on a stretched jaw or sac;
	// keep the authored smooth normal across the much smaller rest facets.
	vec3 face = cross(dFdx(VERTEX), dFdy(VERTEX));
	face *= inversesqrt(max(dot(face, face), 1e-16));
	if (dot(face, VIEW) < 0.0) { face = -face; }
	NORMAL = normalize(mix(NORMAL, face, mix(0.84, 0.27, smoothstep(0.0, 0.85, dot(NORMAL, face)))));
	float flank = smoothstep(0.24, 0.49, abs(bind_position.x));
	float edge = 1.0 - max(dot(NORMAL, VIEW), 0.0);
	skin *= 1.0 + 0.22 * flank * edge * edge;

	// The sac atlas is painted in yellow lobes with dark russet septa and
	// branching veins; the sculpt adds a wider vascular net in vertex tint.
	// Reveal that SAME anatomy from inside as it heats; no flickering noise.
	float lobe = OUTPUT_IS_SRGB ? smoothstep(0.27, 0.79, skin.g) : smoothstep(0.06, 0.59, skin.g);
	float grain = dot(paint, vec3(0.30, 0.55, 0.15));
	vec3 wine = mix(vec3(0.16, 0.023, 0.042), vec3(0.39, 0.086, 0.092), lobe);
	vec3 gold = mix(skin * vec3(1.0, 0.88, 0.75), vec3(1.0, 0.86, 0.52), (0.18 + 0.58 * heat) * lobe);
	ALBEDO = mix(skin, mix(wine, gold, armed), sac);
	EMISSION = sac * armed * gold * mix(0.12, 0.56, lobe) * (1.0 + 1.4 * heat);
	ROUGHNESS = mix(0.55 + 0.12 * (1.0 - grain), 0.40, sac);
	SPECULAR = mix(0.30, 0.43, sac);
	ALBEDO = mix(ALBEDO, vec3(0.0), hit_white);
	EMISSION = mix(EMISSION, vec3(hit_hdr_energy), hit_white);
	// Never write ALPHA: COLOR.a is an organ tag, NOT opacity.
}

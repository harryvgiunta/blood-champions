shader_type spatial;
render_mode cull_back, depth_prepass_alpha, diffuse_burley, specular_schlick_ggx;

uniform int style = 0; // 0 pressure, 1 primary, 2 char
uniform bool release = false;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform float lag = 0.0;
uniform float breadth = 0.18;
uniform float span = 1.0;

varying vec3 rest;
varying float age;

void vertex() {
	rest = VERTEX;
	float mist = UV2.x;
	age = clamp((phase - lag) / max(0.1, 1.0 - lag), 0.0, 1.0);
	float t = rest.z;
	float open_at = 0.025 + 0.047 * mist;
	float unfold = smoothstep(open_at, open_at + (style == 2 ? 0.30 : 0.16), age);
	float tail = smoothstep(0.44, 1.0, age);
	float spring = sin(10.0 * age - 0.5) * exp(-3.7 * age) * unfold;
	float pulse = (style == 0 ? 0.31 : 0.09) * sin(16.0 * age) * exp(-2.1 * age);
	float width = breadth * (0.24 + unfold * (0.81 + pulse + 0.19 * spring));
	// Compression pushes width out before length catches up. The dense
	// crest tightens again; vapour rolls on outward around the separated ends.
	width *= mix(1.0, mist > 0.5 ? 1.29 : 0.53, tail);
	float length_z = span * (0.12 + 0.88 * unfold + 0.19 * spring);
	float roll = -1.42 * (1.0 - unfold) + 0.44 * spring + (0.28 + 0.58 * mist) * tail;
	float theta = roll * t;
	mat2 spin = mat2(vec2(cos(theta), sin(theta)), vec2(-sin(theta), cos(theta)));
	vec2 xy = spin * rest.xy * width;
	vec3 gravity = -vec3(MODEL_MATRIX[0].y, MODEL_MATRIX[1].y, MODEL_MATRIX[2].y);
	float sag = style == 2 ? min(0.41, 0.30 * length_z) * (0.28 * unfold + tail) : 0.0;
	VERTEX = vec3(xy, length_z * t) + gravity * sag * t * t;
	// The bow's compact, finite impression relaxes along its actual axis.
	// The flight root never slides on the shaft's reconciled visible nock.
	if (release) { VERTEX.z += 0.028 + (style == 2 ? 0.40 : 0.26) * unfold; }
	// Inverse transpose of the taper-free scaling, roll and ballistic sag.
	// In particular a char fold's key must travel with it as it peels down.
	vec3 tangent_z = vec3(roll * vec2(-xy.y, xy.x), length_z) + 2.0 * t * gravity * sag;
	vec2 n = spin * NORMAL.xy / width;
	NORMAL = normalize(vec3(n, (NORMAL.z - dot(tangent_z.xy, n)) / max(tangent_z.z, 0.012)));
}

void fragment() {
	float mist = UV2.x;
	// Pigment follows the web, rather than screen-space lines. Keep the
	// crown pale and the hooked lip dark even where a rim has no light.
	float ridge = 1.0 - smoothstep(0.026, 0.115, abs(UV.y - 0.17));
	float nap = sin(21.0 * UV.x - 4.8 * UV.y + 1.7 * sin(6.0 * UV.x + UV2.y));
	float curl = sin(rest.z * 9.0 - age * 2.7 + 2.0 * sin(rest.x * 3.8 + rest.y * 2.6));
	vec3 bone = style == 2 ? vec3(0.83, 0.74, 0.66) : vec3(0.94, 0.83, 0.60);
	vec3 ink = mix(COLOR.rgb, bone, ridge * (style == 2 ? 0.48 : 0.76));
	ink *= 0.94 + 0.065 * nap;
	float ember = 0.0;
	if (style == 2) {
		float charred = smoothstep(-0.5, 0.5, curl + 0.36 * nap);
		ink *= 1.0 - 0.29 * charred;
		ember = ridge * smoothstep(0.32, 0.66, UV.x) * (1.0 - charred) * (1.0 - mist);
		ink = mix(ink, vec3(0.91, 0.45, 0.21), 0.72 * ember);
	}
	vec3 air = style == 2 ? vec3(0.55, 0.50, 0.52) : mix(COLOR.rgb, vec3(0.77, 0.80, 0.78), 0.7);
	ink = mix(ink, air * (0.91 + 0.09 * curl), mist);
	ALBEDO = OUTPUT_IS_SRGB ? ink : pow(max(ink, vec3(0.0)), vec3(2.2));
	ROUGHNESS = style == 2 ? 0.93 : 0.76 + 0.09 * mist;
	SPECULAR = (1.0 - mist) * (style == 2 ? 0.13 : 0.32);
	EMISSION = vec3(0.14, 0.030, 0.008) * ember * (1.0 - age);
	float face = max(dot(normalize(NORMAL), VIEW), 0.0);
	float density = (0.09 + 0.32 * face) * (0.79 + 0.21 * curl);
	density *= 1.0 - smoothstep(0.58, 1.0, UV.x);
	// Full opacity on the lit, closed web; only the lee cuff and dissolving
	// hem blend. The depth prepass seats the pale ridge over its far side.
	float hem = smoothstep(0.68, 1.0, UV.x);
	float ash_fray = style == 2 ? 0.39 * hem * (0.5 + 0.5 * curl) : 0.14 * hem;
	float fade = 1.0 - smoothstep(0.65 - 0.20 * hem, 0.995 - 0.05 * hem, age);
	ALPHA = mix(1.0 - ash_fray, density, mist) * smoothstep(0.0, 0.055, age) * fade;
}

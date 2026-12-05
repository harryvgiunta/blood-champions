shader_type spatial;
render_mode cull_back, depth_draw_never, diffuse_burley, specular_schlick_ggx;

uniform bool impression = false;
uniform float rise = 1.0;
uniform float phase = 1.0;
uniform float spent = 0.0;
varying vec3 rest;
varying vec3 sky_key;
varying float opening;
varying float shock;
varying float strain;

void vertex() {
	rest = VERTEX;
	float t = impression ? min(1.0, phase * 1.58) : rise;
	float h = clamp((VERTEX.y + 0.54) / 0.73, 0.0, 1.0);
	opening = smoothstep(UV2.x + h * 0.09, 0.73 + UV2.x, t);
	// Unfurl from inside the coat, lower sill first. Adjacent sectors come
	// over the previous lap without swinging through the camera.
	float squash = 1.0 - opening;
	float lock = sin(PI * smoothstep(0.45, 1.0, t)) * opening;
	float wave = phase - (0.15 * h + 0.20 * UV2.y);
	shock = sin(PI * smoothstep(0.0, 0.59, wave));
	// A single vault shares load across its scarf joints. Use chest-space
	// position, not pane UV or camera facing; sills hardly move.
	strain = 0.5 + 0.5 * sin(1.64*TIME + 1.7*rest.z - 0.83*rest.x);
	float bow = (strain - 0.5) * opening * sin(PI*h) * (1.0-spent);
	vec3 stretch = vec3(0.60 + 0.40 * opening + 0.055 * lock + 0.018 * shock,
		0.33 + 0.67 * opening, 0.57 + 0.43 * opening + 0.04 * lock + 0.014 * shock);
	stretch += vec3(0.032*bow, -0.010*bow, 0.030*bow);
	float give = smoothstep(0.03 + 0.16 * (1.0 - UV2.y), 0.98, spent);
	stretch *= vec3(1.0 - 0.13 * give, 1.0 - 0.22 * give, 1.0 - 0.13 * give);
	VERTEX *= stretch;
	VERTEX.y -= 0.21 * squash + 0.021 * lock;
	NORMAL = normalize(NORMAL / stretch);
	sky_key = normalize(mat3(VIEW_MATRIX) * vec3(-0.39, 0.85, 0.36));
}

void fragment() {
	vec3 n = normalize(NORMAL), eye = normalize(VIEW);
	float cosine = clamp(dot(n, eye), 0.0, 1.0);
	float fresnel = 0.045 + 0.955 * pow(1.0 - cosine, 4.0);
	// Clear across the broad faces; the thick sill and scarf joints carry colour.
	float foot = 1.0 - smoothstep(-0.45, -0.14, rest.y);
	float lap = 1.0 - smoothstep(0.0, 0.13, min(UV.x, 1.0-UV.x)) * COLOR.a;
	// The perimeter parameter runs around the outer face and back down the
	// inner table. Frost lives in the rolled glass, not on every grazing face.
	float roll = 1.0 - smoothstep(0.017, 0.12, min(min(UV.y, 1.0-UV.y), abs(UV.y-0.5)));
	float cloud = max(lap, roll);
	float polish = max(0.0, dot(reflect(-eye, n), sky_key));
	polish *= polish;
	polish *= polish;
	// One oblique cleavage plane catches sky across the rear of the vault.
	// Project it in chest space; no scene read or second-surface ray required.
	float strip = dot(rest, vec3(-0.38, 1.0, 0.18)) + 0.13 - 0.027*strain;
	float lens = (1.0 - smoothstep(0.015, 0.069, abs(strip))) * (0.35 + 0.65*polish);
	vec3 smoke = mix(vec3(0.066, 0.18, 0.21), vec3(0.10, 0.115, 0.106), foot);
	ALBEDO = mix(smoke, vec3(0.39, 0.55, 0.54), cloud);
	EMISSION = vec3(0.46, 0.66, 0.64)*(0.39*roll + 0.16*lap + 0.45*lens + 0.19*polish)*(1.0 + 0.55*shock);
	ROUGHNESS = 0.12 + 0.35*cloud + 0.055*foot;
	METALLIC = 0.0;
	SPECULAR = 0.62;
	// Never switch an entire sector into opaque prepass depth on an orbit.
	// Only the path and finish change; the far vault and the coat still read.
	float density = 0.15 + 0.075*foot + 0.17*fresnel + 0.32*cloud + 0.12*lens;
	float outflow = impression ? 1.0 - smoothstep(0.68, 1.0, phase) : 1.0;
	outflow *= 1.0 - smoothstep(0.04 + 0.19 * foot, 1.0, spent);
	ALPHA = density * smoothstep(0.0, 0.28, opening) * outflow;
}

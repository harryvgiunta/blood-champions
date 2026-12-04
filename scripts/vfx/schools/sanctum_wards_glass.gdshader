shader_type spatial;
render_mode cull_back, depth_draw_never, diffuse_burley, specular_schlick_ggx;

uniform bool impression = false;
uniform float rise = 1.0;
uniform float phase = 1.0;
uniform float spent = 0.0;
varying vec3 rest;
varying vec3 sky_key;
varying vec3 pane_up;
varying float opening;
varying float shock;
varying float strain;
varying vec3 strip_axis;

void vertex() {
	rest = VERTEX;
	float t = impression ? min(1.0, phase * 1.58) : rise;
	float h = clamp((VERTEX.y + 0.54) / 0.73, 0.0, 1.0);
	opening = smoothstep(UV2.x + h * 0.09, 0.73 + UV2.x, t);
	// Unfurl from inside the coat, lower sill first. Adjacent sectors come
	// over the previous lap; don't swing four shields through the camera.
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
	pane_up = normalize(MODELVIEW_MATRIX[1].xyz);
	strip_axis = normalize(mat3(MODELVIEW_MATRIX)*vec3(-0.32, 1.0, 0.15));
}

void fragment() {
	vec3 n = normalize(NORMAL), eye = normalize(VIEW);
	float cosine = clamp(dot(n, eye), 0.0, 1.0);
	float fresnel = 0.045 + 0.955 * pow(1.0 - cosine, 4.0);
	// Optical path to the second surface. The thick foot absorbs amber;
	// internal light is focused near a *bent surface*, not on a UV outline.
	float foot = 1.0 - smoothstep(-0.45, -0.14, rest.y);
	float lap = 1.0 - smoothstep(0.0, 0.13, min(UV.x, 1.0-UV.x)) * COLOR.a;
	// The perimeter parameter runs around the outer face and back down the
	// inner table. Frost lives in the rolled glass, not on every grazing face.
	float roll = 1.0 - smoothstep(0.017, 0.12, min(min(UV.y, 1.0-UV.y), abs(UV.y-0.5)));
	float mottle = 0.65 + 0.23*sin(39.0*rest.y+9.0*rest.z)*cos(31.0*rest.x-16.0*rest.y);
	float cloud = mottle * max(lap, roll);
	float length_in_glass = (0.23 + 0.37 * foot + 0.39 * cloud) / max(0.36, cosine);
	vec3 transmission = exp(-length_in_glass * vec3(1.75, 0.87, 0.90));
	vec3 bent = refract(-eye, n, 1.0 / 1.53);
	vec3 exit_normal = normalize(n + pane_up * (0.19 + foot * 0.22));
	float caustic = pow(max(0.0, dot(reflect(bent, exit_normal), sky_key)), 13.0);
	caustic *= (0.18 + 0.69 * foot + 0.28 * fresnel + 0.19 * lap) * (1.0 + shock);
	float polish = pow(max(0.0, dot(reflect(-eye, n), sky_key)), 5.0);
	// Trace the transmitted ray a little way into the piece. All four arches
	// intercept the same oblique strip of skylight behind their inner table.
	float strip = dot(rest, vec3(-0.32, 1.0, 0.15)) + 0.058*dot(bent, strip_axis) + 0.15 - 0.025*strain;
	float lens = exp(-440.0*strip*strip) * (0.24 + 0.52*caustic + 0.24*polish);
	vec3 smoke = mix(vec3(0.021, 0.079, 0.09), vec3(0.18, 0.38, 0.39), transmission);
	ALBEDO = mix(smoke, vec3(0.36, 0.49, 0.46), cloud*0.77) + vec3(0.10, 0.15, 0.16)*polish;
	EMISSION = 0.16*smoke + vec3(0.41, 0.58, 0.49)*(caustic + lens)
		+ vec3(0.11, 0.18, 0.20)*fresnel*(0.24 + 0.76*polish);
	ROUGHNESS = 0.12 + 0.35*cloud + 0.055*foot;
	METALLIC = 0.0;
	SPECULAR = 0.62;
	// Never switch an entire sector into opaque prepass depth on an orbit.
	// Only the path and finish change; the far vault and the coat still read.
	float density = clamp(0.23 + 0.14*length_in_glass + 0.19*fresnel + 0.33*cloud, 0.25, 0.82);
	float outflow = impression ? 1.0 - smoothstep(0.68, 1.0, phase) : 1.0;
	outflow *= 1.0 - smoothstep(0.04 + 0.19 * foot, 1.0, spent);
	ALPHA = density * smoothstep(0.0, 0.28, opening) * outflow;
}

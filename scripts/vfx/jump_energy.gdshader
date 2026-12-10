shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;

uniform sampler2D noise_texture : repeat_enable, filter_linear_mipmap;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
varying vec3 cloud_coord;

void vertex() {
	// Close the stock dome into a rounded lobe, including its underside.
	VERTEX = normalize(VERTEX - vec3(0.0, 0.45, 0.0)) * 0.5;
	cloud_coord = VERTEX * 1.8 + NODE_POSITION_WORLD * 0.37;
	NORMAL = normalize(VERTEX);
	float swell = 0.60 + 0.72 * (1.0 - pow(1.0 - phase, 3.0));
	float curl = sin(VERTEX.y * 12.0 + phase * 6.0) * 0.045;
	VERTEX += NORMAL * curl;
	VERTEX *= vec3(swell, 0.85 + phase * 0.35, swell);
}

void fragment() {
	vec3 flow = cloud_coord + vec3(phase * 0.20, -phase * 0.42, phase * 0.13);
	float broad = texture(noise_texture, flow.xz).r;
	float detail = texture(noise_texture, flow.xy * 2.1).g;
	float density = broad * 0.72 + detail * 0.28;
	float face = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	float erode = smoothstep(0.18, 1.0, phase);
	float body = smoothstep(0.18 + erode * 0.58, 0.48 + erode * 0.48, density);
	float rim = pow(1.0 - face, 2.0);
	float silver = smoothstep(0.40, 0.76, density) * 0.18 + rim * 0.12;
	ALBEDO = vec3(0.36 + silver);
	ALPHA = body * smoothstep(0.0, 0.28, face) * (1.0 - smoothstep(0.56, 1.0, phase)) * 0.78;
}

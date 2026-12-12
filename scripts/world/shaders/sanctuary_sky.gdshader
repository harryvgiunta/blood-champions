shader_type sky;
// Foreshorten the soot layer toward the glowing horizon. The sky also gives
// the gilt and obsidian a low ember reflection without a per-frame probe.
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;

void sky() {
	float h = max(EYEDIR.y, 0.0);
	vec2 p = EYEDIR.xz * 0.34 / (h + 0.17);
	vec3 plume = texture(clouds, p).rgb;
	float ash = smoothstep(0.24, 0.74, 0.67 * plume.r + 0.33 * texture(clouds, p * 2.7 + plume.gb * 0.36).g);
	vec3 smoke = mix(vec3(0.058, 0.039, 0.107), vec3(0.265, 0.085, 0.135), ash);
	COLOR = mix(smoke, vec3(0.75, 0.171, 0.073), exp(-h * (4.4 + 5.8 * ash)));
}

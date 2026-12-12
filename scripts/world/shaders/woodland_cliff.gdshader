shader_type spatial;
// Unbroken metre-scale projection over boulders, ledges and the outer bank.
// Use the mesh's own height, not the altitude of the run above Hearthstead.
render_mode diffuse_burley;
uniform sampler2D stone : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D moss : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
varying vec3 place;
varying vec3 surface;

void vertex() {
	place = VERTEX;
	surface = NORMAL;
}

void fragment() {
	vec3 n = normalize(surface);
	vec3 w = pow(abs(n), vec3(5.0));
	w /= max(0.001, dot(w, vec3(1.0)));
	vec2 bank = place.xz + place.y * vec2(0.37, 0.66);
	vec3 wash = texture(noise_map, bank / 18.0).rgb;
	vec3 p = place / 3.8 + (wash.r - 0.5) * 0.13;
	vec3 mineral = texture(stone, p.zy).rgb * w.x + texture(stone, p.xz).rgb * w.y + texture(stone, p.xy).rgb * w.z;
	vec2 nx = texture(relief, p.zy).rg * 2.0 - 1.0;
	vec2 ny = texture(relief, p.xz).rg * 2.0 - 1.0;
	vec2 nz = texture(relief, p.xy).rg * 2.0 - 1.0;
	vec3 grain = vec3(0.0, -nx.y, nx.x) * w.x + vec3(ny.x, 0.0, -ny.y) * w.y + vec3(nz.x, -nz.y, 0.0) * w.z;
	float foot = 1.0 - smoothstep(0.0, 2.6, place.y + 0.8 * (wash.b - 0.5));
	vec4 tuft = texture(moss, bank / 3.3);
	float damp = 0.54 * wash.g + 0.23 * tuft.a + 0.42 * max(n.y, 0.0) + 0.15 * foot;
	float growth = smoothstep(0.45, 0.68, damp);
	vec3 rock = mineral * mix(vec3(0.60, 0.65, 0.68), vec3(0.99, 0.92, 0.81), wash.r);
	ALBEDO = mix(rock, tuft.rgb * vec3(0.81, 0.91, 0.70), growth) * (1.0 - 0.21 * foot);
	ROUGHNESS = mix(0.74, 0.97, growth);
	SPECULAR = 0.19;
	NORMAL = normalize((VIEW_MATRIX * vec4(n + grain * (1.0 - 0.60 * growth), 0.0)).xyz);
}

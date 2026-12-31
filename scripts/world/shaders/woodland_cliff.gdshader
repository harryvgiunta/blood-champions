shader_type spatial;
// Unbroken metre-scale projection over boulders, mossy embankments, and forested hillsides.
// Uses model-scaled local coordinates so non-uniformly scaled boulders and sculpted banks
// match at 1:1 metre scale without picking up the island's lifted altitude (y = 650 m).
render_mode diffuse_burley;
uniform sampler2D stone : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D moss : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
varying vec3 place;
varying vec3 surface;

void vertex() {
	place = (MODEL_MATRIX * vec4(VERTEX, 0.0)).xyz;
	surface = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(surface);
	vec3 w = pow(abs(n), vec3(5.0));
	w /= max(0.001, dot(w, vec3(1.0)));
	vec2 bank = place.xz + place.y * vec2(0.37, 0.66);
	vec3 wash = texture(noise_map, bank / 18.0).rgb;
	vec3 fine = texture(noise_map, bank / 5.5).rgb;
	vec3 p = place / 3.8 + (wash.r - 0.5) * 0.13;
	vec3 mineral = texture(stone, p.zy).rgb * w.x + texture(stone, p.xz).rgb * w.y + texture(stone, p.xy).rgb * w.z;
	vec2 nx = texture(relief, p.zy).rg * 2.0 - 1.0;
	vec2 ny = texture(relief, p.xz).rg * 2.0 - 1.0;
	vec2 nz = texture(relief, p.xy).rg * 2.0 - 1.0;
	vec3 grain = vec3(0.0, -nx.y, nx.x) * w.x + vec3(ny.x, 0.0, -ny.y) * w.y + vec3(nz.x, -nz.y, 0.0) * w.z;
	float foot = 1.0 - smoothstep(-0.2, 2.8, place.y + 0.9 * (wash.b - 0.5));
	vec4 tuft = texture(moss, bank / 3.4);
	// Gentle hilltops & wooded ledges transition cleanly into shaded forest moss + humus loam.
	float slope_soil = smoothstep(0.42, 0.72, n.y);
	// Moss drapes down over upper embankment lips and damp crevices so walls never read as raw concrete.
	float damp = 0.44 * wash.g + 0.24 * tuft.a + 0.62 * max(n.y, 0.0) + 0.22 * foot + 0.14 * fine.g;
	float growth = max(smoothstep(0.42, 0.66, damp), slope_soil);
	vec3 rock = mineral * mix(vec3(0.42, 0.45, 0.46), vec3(0.68, 0.64, 0.56), wash.r);
	vec3 humus = mix(vec3(0.18, 0.15, 0.10), vec3(0.25, 0.26, 0.16), wash.g);
	vec3 forest_moss = tuft.rgb * vec3(0.45, 0.54, 0.35);
	vec3 turf = mix(forest_moss, humus, clamp(smoothstep(0.32, 0.86, wash.r) * 0.58 + slope_soil * 0.22 * fine.b, 0.0, 0.78));
	ALBEDO = mix(rock, turf, growth) * (1.0 - 0.24 * foot);
	ROUGHNESS = mix(0.80, 0.98, growth);
	SPECULAR = mix(0.14, 0.05, slope_soil);
	NORMAL = normalize((VIEW_MATRIX * vec4(n + grain * (1.0 - 0.62 * growth), 0.0)).xyz);
}

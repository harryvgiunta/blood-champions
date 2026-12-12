shader_type spatial;
// The inlay runs across the entire welded deck. It belongs to the stone,
// not a transparent plane hovering above combat decals or the footing ray.
uniform sampler2D paving : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D basalt : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D basalt_relief : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D wear : filter_linear_mipmap, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D seal : filter_linear_mipmap_anisotropic, repeat_disable;
varying vec2 deck;

void vertex() {
	deck = VERTEX.xz;
}

void fragment() {
	vec2 tile = deck / 8.0;
	vec2 fracture = deck / 5.3;
	vec4 ash = texture(wear, deck / 16.0);
	vec3 inlay = texture(seal, deck / 112.0 + 0.5).rgb;
	float gold = inlay.r;
	float enamel = inlay.b;
	// Stagger the charred courses. Feather the joints to a pixel so the
	// causeway doesn't shimmer at the low approach angle.
	vec2 slab = deck / vec2(2.1, 1.35);
	slab.x += 0.5 * mod(floor(slab.y), 2.0);
	vec2 seam = 0.5 - abs(fract(slab) - 0.5);
	float aa = max(0.001, fwidth(deck.y) * 0.28);
	float joint = smoothstep(0.0, 0.013 + aa, min(seam.x, seam.y) + ash.b * 0.006);
	// Individual flags wear through to the cracked bed in patches. Sample
	// the slab key at a fixed mip so derivatives don't bleed across joints.
	float key = textureLod(wear, floor(slab) * vec2(0.217, 0.153), 2.0).r;
	float exposed = smoothstep(0.32, 0.69, key * 0.48 + ash.g * 0.32 + ash.b * 0.2);
	vec3 stone = mix(texture(paving, tile).rgb, texture(basalt, fracture).rgb * 1.25, exposed);
	// Blue slate in the choir, iron-stained flags in the furnace.
	vec3 tint = mix(vec3(0.18, 0.19, 0.26), vec3(0.12, 0.25, 0.34), smoothstep(14.0, 32.0, -deck.x));
	tint = mix(tint, vec3(0.35, 0.19, 0.14), smoothstep(14.0, 32.0, deck.x));
	stone *= tint * (0.53 + 0.92 * ash.r + 0.38 * key) * mix(0.45, 1.0, joint);
	stone = mix(stone, vec3(0.009, 0.008, 0.019) + ash.b * 0.036, enamel);
	ALBEDO = mix(stone, vec3(0.83, 0.54, 0.16) * (0.59 + ash.b * 0.6), gold);
	ROUGHNESS = mix(0.39, 0.84, exposed) * (1.0 - 0.45 * enamel - 0.52 * gold);
	METALLIC = 0.52 * gold;
	NORMAL_MAP = mix(texture(relief, tile).rgb, texture(basalt_relief, fracture).rgb, exposed);
	NORMAL_MAP_DEPTH = mix(0.35, 0.68, exposed) * (1.0 - 0.76 * enamel - 0.6 * gold);
	float pulse = 1.0 + 0.16 * sin(length(deck) * 0.66 - TIME * 1.9);
	EMISSION = vec3(0.12, 0.064, 0.012) * gold + vec3(1.83, 0.42, 0.038) * inlay.g * pulse;
}

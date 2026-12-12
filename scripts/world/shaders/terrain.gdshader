shader_type spatial;
// The ground: four tiled layers - grass, forest-floor litter, trodden dirt and
// rock - blended by weights that come from the world, and by their own heights.
//
// * Dirt is the worn ground: the ground map's red channel (the warband's
//   half-metre bake of its lanes, yards and ruts) or the mesh's vertex alpha (the
//   frontier's per-vertex paths), whichever is larger. The map's green channel is
//   wet: darker albedo, a glossier surface.
// * Rock is the slope, litter is a broad noise patchwork over the rest, and grass
//   is what is left.
// * Every layer's albedo alpha is its height. Where two layers share a texel the
//   taller one wins, so a dirt edge is grass blades standing in soil and stones
//   breaking through it, never a linear cross-fade - and never the shape of the
//   mesh's triangles.
// * Nearby grass, litter and dirt alternate between a straight and a turned
//   tile in broad patches. Only the hand-over needs both. At distance the turn
//   fades out, leaving one mip-filtered albedo/height per contributing layer.
//
// Normals are the layers' own tangent maps, blended with the same weights and
// laid on the mesh normal in world space (UVs are world x/z, so the frame is
// world-aligned); they and the height contrast fade with distance so far
// hillsides stay calm.
render_mode cull_back;

uniform sampler2D grass_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D litter_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D litter_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// Linear data, not colour: R broad patches, G medium, B fine/clumpy, A broad.
uniform sampler2D noise_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
// R wear, G wet. Unset (black) where a scene carries its paths in vertex alpha.
uniform sampler2D ground_map : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform vec2 ground_map_origin = vec2(0.0);
uniform vec2 ground_map_size = vec2(1.0);
// Attenuate broad vertex wear where a finer path survey is also available.
uniform float vertex_wear : hint_range(0.0, 1.0) = 1.0;
// Linear light remaining under the planted stand. Origin XZ and inverse span;
// a zero span leaves other terrain materials on their original sampling path.
uniform sampler2D ground_light : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform vec3 ground_light_region = vec3(0.0);

uniform vec4 grass_tint : source_color = vec4(1.0);
uniform vec4 grass_dry_tint : source_color = vec4(1.0);
uniform vec4 litter_tint : source_color = vec4(1.0);
uniform vec4 dirt_tint : source_color = vec4(1.0);
uniform vec4 rock_tint : source_color = vec4(1.0);
uniform float tile = 4.0;
uniform float litter_tile = 3.2;
uniform float dirt_tile = 5.0;
uniform float rock_tile = 4.0;
// Share of the open ground that is fallen leaves rather than grass, and share of
// the grass that is dry.
uniform float litter_cover : hint_range(0.0, 1.0) = 0.3;
uniform float dry_cover : hint_range(0.0, 1.0) = 0.3;
// How far a layer's height can override its weight, and how wide the hand-over
// between two layers is.
uniform float blend_contrast = 0.55;
uniform float blend_softness = 0.1;
// Centres each layer's height on 0.5 (grass, litter, dirt, rock; the authored
// means are about 0.40/0.51/0.28/0.59), so the weights decide how much of each
// layer shows and the heights only decide where. Without it the low-lying dirt
// lost every hand-over and a worn line read as leaves.
uniform vec4 height_offset = vec4(0.10, -0.01, 0.22, -0.09);
uniform float normal_strength = 1.0;
// Strength of the broad warm/cool pigment washes (not light or emissive).
uniform float detail_strength = 1.0;
uniform vec2 detail_fade = vec2(70.0, 140.0);

varying vec3 v_world;
varying vec3 v_world_normal;

// The second read of a layer: turned by 0.62 rad and 1.31x larger.
const float TURN_S = 0.58104;
const float TURN_C = 0.81388;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 unpack_normal(vec3 t) {
	vec2 xy = t.xy * 2.0 - 1.0;
	return vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
}

// coords packs the straight and turned world projections. Its screen gradients
// are taken *before* any layer/pick branches, even at grazing angles.
vec4 layer(sampler2D albedo_tex, sampler2D normal_tex, bool candidate, vec4 coords,
		vec4 dx, vec4 dy, float scale, float turn, float detail, out vec3 flat_normal) {
	flat_normal = vec3(0.0, 1.0, 0.0);
	if (!candidate) {
		return vec4(0.0);
	}
	vec4 uv = coords / scale + vec4(0.0, 0.0, 0.37, 0.71);
	vec4 gx = dx / scale;
	vec4 gy = dy / scale;
	vec4 a = vec4(0.0);
	vec4 b = vec4(0.0);
	// The heights can move the turn by at most 0.18. Outside the interval
	// [0.32 - 0.18, 0.68 + 0.18] one projection cannot affect the result.
	if (turn < 0.86) {
		a = textureGrad(albedo_tex, uv.xy, gx.xy, gy.xy);
	}
	if (turn > 0.14) {
		b = textureGrad(albedo_tex, uv.zw, gx.zw, gy.zw);
	}
	float blend = smoothstep(0.32, 0.68, turn + 0.18 * (b.a - a.a));
	if (detail > 0.0) {
		vec3 na = vec3(0.0);
		vec3 nb = vec3(0.0);
		if (blend < 1.0) {
			vec3 t = unpack_normal(textureGrad(normal_tex, uv.xy, gx.xy, gy.xy).rgb);
			na = vec3(t.x, t.z, -t.y);
		}
		if (blend > 0.0) {
			vec3 t = unpack_normal(textureGrad(normal_tex, uv.zw, gx.zw, gy.zw).rgb);
			nb = vec3(TURN_C * t.x - TURN_S * t.y, t.z, -TURN_S * t.x - TURN_C * t.y);
		}
		flat_normal = mix(na, nb, blend);
	}
	return mix(a, b, blend);
}

void fragment() {
	vec2 p = v_world.xz;
	float distance_to_camera = length(VERTEX);
	float detail = 1.0 - smoothstep(detail_fade.x, detail_fade.y, distance_to_camera);
	// Long banks of colour across the view; the second, smaller field is for
	// the broken margins only. Both are packed, filtered data reads.
	vec4 broad = texture(noise_texture, p / vec2(66.0, 43.0));
	vec4 fine = texture(noise_texture, p / 16.5 + vec2(0.43, 0.17));

	// --- weights from the world
	vec2 worn = texture(ground_map, (p - ground_map_origin) / ground_map_size).rg;
	float wear = max(clamp(COLOR.a * vertex_wear, 0.0, 1.0), worn.r);
	float wet = worn.g;
	vec3 geometric = normalize(v_world_normal);
	float slope = 1.0 - clamp(geometric.y, 0.0, 1.0);
	float rock = smoothstep(0.16, 0.52, slope + (fine.b - 0.5) * (0.06 + 0.10 * detail));
	// A worn edge is ragged: the fine noise pushes it in and out, but only inside
	// its own transition, so untouched ground stays untouched and bare earth bare.
	float edge = wear * (1.0 - wear) * 4.0;
	float dirt = clamp(wear + (fine.b - 0.5) * (0.24 + 0.28 * detail) * edge, 0.0, 1.0);
	// Leaves settle on the shoulder, not on the polished centre of a track.
	float litter = litter_cover > 0.0 ? smoothstep(0.32, 0.72,
		broad.r + litter_cover - 0.5 + edge * 0.12) : 0.0;
	float dry = smoothstep(0.36, 0.76, broad.g + dry_cover - 0.5 + 0.10 * edge);
	vec4 weight;
	weight.w = rock;
	weight.z = (1.0 - rock) * dirt;
	float rest = (1.0 - rock) * (1.0 - dirt);
	weight.y = rest * litter;
	weight.x = rest * (1.0 - litter);

	// --- the layers
	// With heights clamped to [0,1], a layer cannot win if even its best
	// score falls below the strongest raw weight minus the blend width. This
	// also skips weak but nonzero layers without clipping a dirt/rock boundary.
	float strongest = max(max(weight.x, weight.y), max(weight.z, weight.w));
	float contrast = blend_contrast * mix(0.35, 1.0, detail);
	vec4 reach = clamp(weight * 4.0, 0.0, 1.0);
	float softness = blend_softness + (1.0 - detail) * 0.12;
	bvec4 candidate = greaterThan(weight + reach * contrast, vec4(strongest - softness));
	// Break up the long straight rows of a distant tile without sampling a
	// second projection there. Both colour and height follow the same warp.
	vec2 paint_p = p + (broad.rg - 0.5) * 1.4;
	vec2 turned = vec2(TURN_C * paint_p.x - TURN_S * paint_p.y,
		TURN_S * paint_p.x + TURN_C * paint_p.y) / 1.31;
	vec4 coords = vec4(paint_p, turned);
	float footprint = mix(2.8, 1.0, detail);
	vec4 dx = dFdx(coords) * footprint;
	vec4 dy = dFdy(coords) * footprint;
	float pick = smoothstep(0.38, 0.62, broad.a);
	vec3 n_grass;
	vec3 n_litter;
	vec3 n_dirt;
	vec3 n_rock;
	vec4 grass = layer(grass_texture, grass_normal, candidate.x, coords, dx, dy, tile, pick * detail, detail, n_grass);
	vec4 leaves = layer(litter_texture, litter_normal, candidate.y, coords, dx, dy, litter_tile, (1.0 - pick) * detail, detail, n_litter);
	vec4 soil = layer(dirt_texture, dirt_normal, candidate.z, coords, dx, dy, dirt_tile, pick * detail, detail, n_dirt);
	vec4 stone = layer(rock_texture, rock_normal, candidate.w, coords, dx, dy, rock_tile, 0.0, detail, n_rock);

	// --- height blend: the taller texel wins where two layers share the ground
	vec4 heights = clamp(vec4(grass.a, leaves.a, soil.a, stone.a) + height_offset, 0.0, 1.0);
	vec4 x = weight + heights * contrast * reach;
	float top = max(max(x.x, x.y), max(x.z, x.w)) - softness;
	vec4 share = max(x - top, vec4(0.0));
	share /= max(dot(share, vec4(1.0)), 0.0001);

	vec3 grass_colour = grass.rgb * mix(grass_tint.rgb, grass_dry_tint.rgb, dry);
	vec3 albedo = grass_colour * share.x + leaves.rgb * litter_tint.rgb * share.y
		+ soil.rgb * dirt_tint.rgb * share.z + stone.rgb * rock_tint.rgb * share.w;
	float height = dot(heights, share);
	// The warm clay and green turf turn cooler together in broad depressions.
	// Use the metre-scale field, not the fleck channel that lives in the joins.
	float bank = smoothstep(0.25, 0.78, broad.a * 0.66 + broad.g * 0.34);
	vec3 wash = mix(vec3(0.85, 0.93, 1.02), vec3(1.08, 1.02, 0.90), bank);
	albedo *= mix(vec3(1.0), wash, detail_strength);

	// --- wet ground: darker and glossier, the low texels first
	float damp = clamp(wet * (1.25 - 0.5 * height), 0.0, 1.0);
	albedo *= mix(1.0, 0.42, damp);
	if (ground_light_region.z > 0.0) {
		float shade = 1.0 - texture(ground_light, (p - ground_light_region.xy) * ground_light_region.z).r;
		albedo *= vec3(1.0) - shade * vec3(1.08, 0.97, 0.80);
	}
	ALBEDO = albedo * COLOR.rgb;
	float roughness = dot(vec4(0.86, 0.9, 0.95, 0.84), share);
	ROUGHNESS = mix(roughness, 0.3, damp);
	SPECULAR = mix(0.3, 0.5, damp);
	AO = mix(0.83, 1.0, height);

	// --- normals: the blended layer normal laid on the mesh's own
	vec3 flat_normal = n_grass * share.x + n_litter * share.y + n_dirt * share.z + n_rock * share.w;
	flat_normal.xz *= normal_strength * detail * (1.0 - 0.6 * damp);
	vec3 tangent = normalize(vec3(geometric.y, -geometric.x, 0.0));
	vec3 bitangent = cross(tangent, geometric);
	vec3 world_normal = normalize(tangent * flat_normal.x + geometric * max(flat_normal.y, 0.05)
		+ bitangent * flat_normal.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(world_normal, 0.0)).xyz);
}

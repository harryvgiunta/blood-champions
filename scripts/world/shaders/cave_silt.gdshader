shader_type spatial;
render_mode diffuse_lambert;

// The walkable heightfield has a natural XZ projection. Keep the chamber's
// triplanar rock on walls, not on every pixel under the player's feet.
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_orh : filter_linear_mipmap, repeat_enable;
uniform sampler2D floor_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D floor_orh : filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D floor_normal : hint_normal, filter_linear_mipmap, repeat_enable;
// Local XZ contact field. White outside the compact arenas.
uniform sampler2D ground_light : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform float ground_scale = 0.0;
uniform sampler2D noise_texture : filter_linear_mipmap, repeat_enable;
uniform float rock_tile;
uniform float floor_tile;
uniform vec3 rock_tint : source_color;
uniform vec3 floor_tint : source_color;
uniform vec3 growth_tint : source_color;
uniform float growth;
uniform float wetness;
uniform float pools;
varying vec2 bank_uv;
varying vec4 scan_uv;
varying vec3 plane;
varying vec2 ground_uv;

void vertex() {
	// The mesh is already in the floor plan's frame. Moving the island onto
	// its lift must not move the sediment banks relative to the formations.
	vec2 p = VERTEX.xz;
	bank_uv = vec2(p.x + 0.32 * p.y, p.y - 0.18 * p.x) / vec2(55.0, 32.0);
	scan_uv = vec4(p * rock_tile, p * floor_tile);
	plane = NORMAL;
	ground_uv = p * ground_scale + 0.5;
}

void fragment() {
	// Wide, connected deposits interrupted by shelves of bedrock. The silt
	// scan supplies grain within a bank, not the shape of the bank itself.
	vec4 banks = texture(noise_texture, bank_uv);
	vec2 rock_uv = scan_uv.xy + banks.rg * 0.18;
	vec2 silt_uv = scan_uv.zw;
	// Both heights lie in [0, 1]. Outside this band one scan cannot
	// contribute even at the extremes of either height map. In the mixed
	// band keep both height reads, but fetch pigment only where it contributes.
	// Derivatives stay outside non-uniform branches, including at bank edges.
	vec2 rx = dFdx(rock_uv), ry = dFdy(rock_uv);
	vec2 sx = dFdx(silt_uv), sy = dFdy(silt_uv);
	vec3 rock = vec3(0.0), silt = vec3(0.0);
	if (banks.r < 0.65) { rock = textureGrad(rock_orh, rock_uv, rx, ry).rgb; }
	if (banks.r > 0.18) { silt = textureGrad(floor_orh, silt_uv, sx, sy).rgb; }
	float deposit = smoothstep(0.32, 0.51, banks.r + 0.14 * (silt.b - rock.b));
	vec3 ledge = vec3(0.0), grain = vec3(0.0);
	if (deposit < 1.0) { ledge = textureGrad(rock_albedo, rock_uv, rx, ry).rgb * rock_tint * 0.76; }
	if (deposit > 0.0) { grain = textureGrad(floor_albedo, silt_uv, sx, sy).rgb; }
	// Keep the gravel at boot scale. At bow range the pale chips disappear
	// into the ochre-grey wash; a running silhouette stays a continuous mark.
	float far = smoothstep(6.0, 32.0, -VERTEX.z);
	float dust = OUTPUT_IS_SRGB ? 0.45 : 0.17;
	vec3 wash = mix(grain, vec3(dust), 0.56 + 0.29 * far) * floor_tint;
	wash *= mix(vec3(0.76, 0.70, 0.62), vec3(1.08, 1.02, 0.91), smoothstep(0.30, 0.70, banks.a));
	vec3 pigment = mix(ledge, wash, deposit);
	float film = growth * smoothstep(0.54, 0.74, banks.a) * (1.0 - 0.65 * deposit);
	pigment = mix(pigment, growth_tint, film * 0.45);
	float pool = pools * smoothstep(0.53, 0.70, banks.g - 0.06 * mix(rock.b, silt.b, deposit));
	float damp = wetness * 0.28 + pool * 0.75;
	float occlusion = mix(rock.r, silt.r, deposit);
	float contact = texture(ground_light, ground_uv).r;
	ALBEDO = pigment * (1.0 - 0.38 * damp) * mix(0.85, 1.0, occlusion) * contact;
	ROUGHNESS = mix(0.90, 0.27, damp);
	SPECULAR = mix(0.18, 0.46, damp);
	// Both OpenGL maps run right along +X and up along -Z. Project onto
	// the actual ramp plane, calming the relief under the water and at range.
	vec2 relief = vec2(0.0);
	if (far < 1.0) {
		vec2 a = vec2(0.0), b = vec2(0.0);
		if (deposit < 1.0) { a = textureGrad(rock_normal, rock_uv, rx, ry).rg * 2.0 - 1.0; }
		if (deposit > 0.0) { b = textureGrad(floor_normal, silt_uv, sx, sy).rg * 2.0 - 1.0; }
		relief = mix(a, b, deposit) * (0.65 - 0.48 * damp) * (1.0 - far);
	}
	vec3 n = normalize(plane);
	vec3 right = normalize(vec3(n.y, -n.x, 0.0));
	n = normalize(n + right * relief.x + cross(n, right) * relief.y);
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n, 0.0)).xyz);
	AO = occlusion;
}

shader_type spatial;
// Lit fractured stone. The mesh supplies the planes; the scan
// supplies pigment and cavities. Long clay lenses, not repeating bright
// lines, separate the cool host rock from the rust left in the cleavage.
render_mode cull_back, diffuse_lambert;

uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_orh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D floor_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// Linear data, not colour: R broad, G medium, B fine/clumpy, A broad.
uniform sampler2D noise_texture : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 rock_tint : source_color = vec3(1.0);
uniform vec3 floor_tint : source_color = vec3(1.0);
// What the water leaves on the stone it runs down (a multiplier).
uniform vec3 stain_tint : source_color = vec3(0.62, 0.5, 0.38);
uniform vec3 growth_tint : source_color = vec3(0.24, 0.32, 0.18);
// Repeats per metre.
uniform float rock_tile = 0.3;
uniform float floor_tile = 0.33;
uniform vec3 bed_colour : source_color = vec3(0.48, 0.46, 0.43);
// How readily up-facing rock takes the floor layer.
uniform float sediment : hint_range(0.0, 1.0) = 0.6;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float streaks : hint_range(0.0, 1.0) = 0.5;
uniform float growth : hint_range(0.0, 1.0) = 0.0;

varying vec3 plan_position;
varying vec3 plan_normal;
varying vec2 bed_uv;

void vertex() {
	// Both the room skin and merged relief are built in plan coordinates.
	plan_position = VERTEX;
	plan_normal = NORMAL;
	// Affine in plan space: identical on a large lintel or a dense wall.
	bed_uv = vec2(dot(VERTEX, vec3(1.0, 0.26, 0.73)), dot(VERTEX, vec3(0.16, 1.0, -0.31))) / vec2(51.0, 30.0);
}

void fragment() {
	vec3 p = plan_position;
	vec3 n = normalize(plan_normal);

	// Triplanar colour and ORH. Each plane's image-up is world +y on the walls and
	// world -z on floors and roofs; its image-right is chosen so the tangent frame
	// is right-handed about the face it projects onto. A plane with next to no
	// weight is skipped; the reads take their gradients from outside the branch so
	// the mips stay right where neighbouring pixels take different branches.
	// The normalization of the geometric normal cancels in the plane ratios.
	vec3 a = abs(plan_normal);
	vec3 sg = vec3(n.x >= 0.0 ? 1.0 : -1.0, n.y >= 0.0 ? 1.0 : -1.0, n.z >= 0.0 ? 1.0 : -1.0);
	vec2 uv_x = vec2(-p.z * sg.x, -p.y) * rock_tile;
	vec2 uv_y = vec2(p.x * sg.y, p.z) * rock_tile + vec2(0.37, 0.61);
	vec2 uv_z = vec2(p.x * sg.z, -p.y) * rock_tile + vec2(0.71, 0.13);
	vec4 beds = texture(noise_texture, bed_uv);
	uv_x += beds.rg * 0.19;
	uv_z += beds.ba * 0.21;
	vec2 dx_x = dFdx(uv_x);
	vec2 dy_x = dFdy(uv_x);
	vec2 dx_y = dFdx(uv_y);
	vec2 dy_y = dFdy(uv_y);
	vec2 dx_z = dFdx(uv_z);
	vec2 dy_z = dFdy(uv_z);
	vec3 albedo, orh;
	vec3 relief = vec3(0.0);
	float distance_fade = smoothstep(4.0, 36.0, -VERTEX.z);
	// Tangent offsets only: no flat-map component to bias a blended face
	// towards its dominant axis. Match the signed projection on each plane.
	vec3 tx = vec3(0.0, 0.0, -sg.x);
	vec3 ty = vec3(sg.y, 0.0, 0.0);
	vec3 tz = vec3(sg.z, 0.0, 0.0);
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 back = vec3(0.0, 0.0, -1.0);
	// On a single-plane face both other axes were already skipped by the
	// 0.004 cutoff: 0.33^5 < 0.004. Do not compute powers, normalize weights
	// and traverse three sampling branches just to get back that one texel.
	bool px = max(a.y, a.z) < 0.33 * a.x;
	bool py = max(a.x, a.z) < 0.33 * a.y;
	bool pz = max(a.x, a.y) < 0.33 * a.z;
	if (px || py || pz) {
		vec2 uv = px ? uv_x : (py ? uv_y : uv_z);
		vec2 dx = px ? dx_x : (py ? dx_y : dx_z);
		vec2 dy = px ? dy_x : (py ? dy_y : dy_z);
		albedo = textureGrad(rock_albedo, uv, dx, dy).rgb;
		orh = textureGrad(rock_orh, uv, dx, dy).rgb;
		if (distance_fade < 1.0) {
			vec2 bump = textureGrad(rock_normal, uv, dx, dy).rg * 2.0 - 1.0;
			relief = (px ? tx : (py ? ty : tz)) * bump.x + (py ? back : up) * bump.y;
		}
	} else {
		vec3 sq = a * a;
		vec3 w = sq * sq * a;
		w *= step(vec3(dot(w, vec3(0.004))), w);
		w /= max(dot(w, vec3(1.0)), 1e-12);
		albedo = vec3(0.0);
		orh = vec3(0.0);
		if (w.x > 0.0) {
			albedo += textureGrad(rock_albedo, uv_x, dx_x, dy_x).rgb * w.x;
			orh += textureGrad(rock_orh, uv_x, dx_x, dy_x).rgb * w.x;
			if (distance_fade < 1.0) {
				vec2 bump = textureGrad(rock_normal, uv_x, dx_x, dy_x).rg * 2.0 - 1.0;
				relief += (tx * bump.x + up * bump.y) * w.x;
			}
		}
		if (w.y > 0.0) {
			albedo += textureGrad(rock_albedo, uv_y, dx_y, dy_y).rgb * w.y;
			orh += textureGrad(rock_orh, uv_y, dx_y, dy_y).rgb * w.y;
			if (distance_fade < 1.0) {
				vec2 bump = textureGrad(rock_normal, uv_y, dx_y, dy_y).rg * 2.0 - 1.0;
				relief += (ty * bump.x + back * bump.y) * w.y;
			}
		}
		if (w.z > 0.0) {
			albedo += textureGrad(rock_albedo, uv_z, dx_z, dy_z).rgb * w.z;
			orh += textureGrad(rock_orh, uv_z, dx_z, dy_z).rgb * w.z;
			if (distance_fade < 1.0) {
				vec2 bump = textureGrad(rock_normal, uv_z, dx_z, dy_z).rg * 2.0 - 1.0;
				relief += (tz * bump.x + up * bump.y) * w.z;
			}
		}
	}
	// At bow range, broad split faces and the shadow below a lip should
	// survive, not the white edges of a hundred individual chips.
	vec3 face = n + (relief - n * dot(relief, n)) * (0.78 * (1.0 - distance_fade));
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(face, 0.0)).xyz);
	albedo = mix(albedo, bed_colour, 0.21 + 0.46 * distance_fade) * rock_tint;
	float side = 1.0 - abs(n.y);
	float shelf = smoothstep(0.44, 0.85, n.y);
	float silt = sediment * shelf * smoothstep(0.13, 0.66, beds.g - 0.38 * orh.b);
	vec2 uv_f = p.xz * floor_tile;
	vec2 dx_f = dFdx(uv_f);
	vec2 dy_f = dFdy(uv_f);
	if (silt > 0.01) {
		vec3 sand = textureGrad(floor_albedo, uv_f, dx_f, dy_f).rgb;
		albedo = mix(albedo, sand * floor_tint, silt * 0.7);
	}
	// Lenses terminate rather than running round the room like wallpaper.
	float lens = smoothstep(0.44, 0.62, beds.g + (beds.r - 0.5) * 0.65);
	float rind = lens * smoothstep(0.31, 0.67, beds.a) * side;
	albedo *= mix(vec3(0.77, 0.82, 0.86), vec3(1.14, 1.04, 0.91), lens);
	albedo *= mix(vec3(1.0), stain_tint, rind * (0.28 + 0.34 * streaks));
	albedo = mix(albedo, growth_tint, growth * shelf * lens * 0.40);
	float wet = wetness * (0.36 + 0.43 * rind + 0.21 * (1.0 - orh.b));
	ALBEDO = albedo * (1.0 - 0.32 * wet) * mix(0.81, 1.0, orh.r);
	ROUGHNESS = mix(max(0.66, orh.g), 0.44, wet);
	SPECULAR = mix(0.18, 0.32, wet);
	AO = orh.r;
}

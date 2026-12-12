shader_type spatial;
// A soft key from above the portal and the real moving lamp share the same
// tangent frame. Keep the silver legible even in the dark of a cave.
render_mode ambient_light_disabled, shadows_disabled, fog_disabled;

uniform sampler2D pigment : source_color, repeat_disable, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, repeat_disable, filter_linear_mipmap_anisotropic;
uniform sampler2D finish : repeat_disable, filter_linear_mipmap;
uniform vec3 aura : source_color;
varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	vec3 paint = texture(pigment, UV).rgb;
	vec3 orm = texture(finish, UV).rgb;
	vec2 bump = (texture(relief, UV).rg * 2.0 - 1.0) * 0.82;
	vec3 n = normalize(NORMAL + TANGENT * bump.x + BINORMAL * bump.y);
	NORMAL = n;
	vec3 ray = reflect(-VIEW, n);
	float rim = pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 2.7);
	float lift = max(0.0, dot(n, vec3(-0.46, 0.69, 0.56)));
	// The chased bands catch the high window and a narrow, cooler strip below.
	float tilt = ray.y - 0.33 * ray.x + 0.13 * sin(TIME * 1.7);
	float sky = smoothstep(-0.12, 0.33, tilt) + 0.53 * smoothstep(0.61, 0.83, -tilt);
	float gloss = 1.0 - orm.g;
	float gleam = smoothstep(0.79, 0.98, 1.0 - abs(tilt - 0.43)) * gloss;
	vec3 silver = paint * (0.26 + 0.65 * lift + (0.31 * sky + gleam * 0.48) * orm.b);
	vec3 glint = mix(vec3(1.0, 0.91, 0.72), paint, orm.b * 0.6) * gleam;
	vec3 reflected = (0.12 * max(0.0, -n.y) + rim * 0.64) * mix(aura, vec3(0.84, 0.95, 1.0), 0.38);
	// A vein of light travels through the jewel, never over the silhouette.
	float vein = 0.5 + 0.5 * sin(dot(local, vec3(31.0, -20.0, 8.0)) + 2.2 * TIME + paint.g * 4.0);
	vec3 stone = mix(aura, vec3(0.98, 1.0, 1.0), 0.13 + 0.54 * lift * lift);
	stone *= (0.43 + 0.53 * paint.g + 0.22 * vein + 0.36 * sky);
	EMISSION = mix(stone, silver, smoothstep(0.18, 0.46, orm.b)) * orm.r + reflected + glint * 0.48;
	ALBEDO = paint;
	ROUGHNESS = orm.g;
	METALLIC = orm.b;
}

void light() {
	// Gate lamps are less than a metre from the enamel. Limit the key's
	// response rather than allowing a passing flash to bleach the whole face.
	vec3 bounce = min(LIGHT_COLOR * ATTENUATION, vec3(1.0));
	float gloss = pow(max(0.0, dot(NORMAL, normalize(LIGHT + VIEW))), mix(86.0, 12.0, ROUGHNESS));
	SPECULAR_LIGHT += bounce * gloss * 0.33;
	DIFFUSE_LIGHT += bounce * max(0.0, dot(NORMAL, LIGHT)) * 0.09;
}

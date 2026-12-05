shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform bool deep = false;
uniform bool grip_only = false;
varying vec3 cut;
varying float mineral;
varying float flake;
varying float grain_seed;
varying float note;
varying float visibility;

vec3 turn(vec3 v, vec3 axle, float a) {
	return v * cos(a) + cross(axle, v) * sin(a) + axle * dot(axle, v) * (1.0 - cos(a));
}

void vertex() {
	vec3 hinge = vec3(UV2.x, 0.0, UV2.y);
	vec3 p = VERTEX - hinge;
	cut = p;
	mineral = COLOR.r;
	grain_seed = COLOR.g;
	flake = COLOR.b;
	vec2 radial = normalize(UV2);
	vec3 axle = vec3(radial.y, 0.0, -radial.x);
	float distance_m = length(UV2);
	float course = clamp((distance_m - .56) / 1.31, 0.0, 1.0);
	float delay = grip_only ? .07 * grain_seed : course * (deep ? .37 : .40);
	float age = clamp((phase - delay) / (1.0 - delay), 0.0, 1.0);
	float rise = smoothstep(0.0, deep ? .17 : .115, age);
	float seat = smoothstep(deep ? .49 : .44, 1.0, age);
	float lift = rise * (1.0 - seat);
	float ringback = sin(clamp((age - .20) / .64, 0.0, 1.0) * 6.283185) * lift;
	note = lift;
	visibility = lift;
	if (grip_only) {
		// The three tongues issue from one tight knot and ring down into it.
		float spread = (deep ? .094 : .056) * lift;
		VERTEX = turn(VERTEX, vec3(1.0,0.0,0.0), ringback * (deep ? .38 : .26));
		VERTEX *= max(.005, rise * (1.0 - seat));
		VERTEX.x += sign(hinge.x) * spread;
		NORMAL = turn(NORMAL, vec3(1.0,0.0,0.0), ringback * (deep ? .38 : .26));
	} else {
		// Heel on the bedding plane. The first pressure pass prises just the
		// short faces clear; the bass afterstroke exposes the taller cut and
		// rolls it out further before the rock seats under its own weight.
		float height = max(.035, lift * (deep ? 1.15 : .74));
		p.y *= height;
		NORMAL.y /= height;
		float rock = lift * (deep ? .53 : .28) + ringback * (deep ? .19 : .075);
		p = turn(p, axle, rock);
		NORMAL = turn(NORMAL, axle, rock);
		VERTEX = hinge + p - vec3(0.0, (1.0 - lift) * .16, 0.0);
	}
	NORMAL = normalize(NORMAL);
}

float vhash(vec2 p) {
	vec3 a = fract(vec3(p.xyx) * vec3(.1031,.1099,.0967));
	a += dot(a, a.yzx + 31.42);
	return fract((a.x + a.y) * a.z);
}

float field(vec2 p) {
	vec2 k = floor(p);
	vec2 t = fract(p);
	t *= t * (3.0 - 2.0 * t);
	return mix(mix(vhash(k), vhash(k + vec2(1.0,0.0)), t.x),
		mix(vhash(k + vec2(0.0,1.0)), vhash(k + vec2(1.0)), t.x), t.y);
}

void fragment() {
	if (visibility < .012) { discard; }
	vec2 uv = cut.xz + cut.y * vec2(.43,-.74) + grain_seed * vec2(2.1,5.3);
	float layer = field(vec2(uv.x * 8.0, cut.y * 53.0 + cut.z * 6.0 + grain_seed * 7.0));
	float patch = field(uv * 11.0);
	float lichen = smoothstep(.54, .82, patch) * smoothstep(.38, .72, layer);
	float grazing = pow(1.0 - max(dot(normalize(NORMAL), VIEW), 0.0), 2.0);
	vec3 coal = mix(vec3(.073,.086,.103), vec3(.215,.25,.246), layer * .77 + .23 * flake);
	vec3 skin = mix(coal, vec3(.32,.36,.17), lichen * .84);
	float rough = .31 + .37 * lichen + .10 * patch;
	float metal = .05;
	float gleam = .035;
	if (mineral > .18 && mineral < .51) {
		skin = mix(skin, vec3(.30,.37,.37), .43 + .15 * layer);
		rough += .12;
	} else if (mineral >= .51 && mineral < .85) {
		// A milky vein crosses the whole section, high on one end and low on
		// the other. The resonant gleam stays in mineral, never the entire bed.
		skin = mix(vec3(.51,.61,.56), vec3(.91,.91,.73), patch + (1.0-patch)*.27*flake);
		gleam = .10 + note * (deep ? .49 : .26);
		rough = .37;
	} else if (mineral >= .85) {
		// Broad cleavage faces catch at separate angles; no tiny glitter noise.
		vec3 mica = mix(vec3(.27,.34,.34), vec3(.59,.65,.55), .68 * grazing + .32 * flake);
		skin = mix(mica, vec3(.36,.40,.21), lichen * .40);
		rough = .23 + .14 * lichen;
		metal = .28;
		gleam = .065 + .15 * grazing * note;
	}
	ALBEDO = skin;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = .52;
	EMISSION = skin * gleam;
}

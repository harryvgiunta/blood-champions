shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform bool impression = false;
uniform float rise = 1.0;
uniform float phase = 1.0;
uniform float spent = 0.0;
varying vec3 strata;
varying float push;
varying float bed_open;

void vertex() {
	strata = VERTEX;
	float t = impression ? min(1.0, 1.52 * phase) : rise;
	float delay = UV2.x + 0.064 * abs(VERTEX.z);
	bed_open = smoothstep(delay, delay + 0.54, t);
	float up = bed_open;
	float lag = sin(PI * smoothstep(0.29 + delay, 0.61 + delay, t));
	float felt = smoothstep(0.02 + delay, 0.53 + delay, phase);
	push = sin(PI * felt);
	// The bed grows out through the sleeve, never from empty space off
	// the body. Its lower, cantilevered lip is last to ease into place.
	float edge = 1.0 - smoothstep(0.05, 0.29, UV.y);
	vec3 expand = vec3(0.68 + 0.32 * up + 0.039 * lag + 0.027 * push * edge,
		0.41 + 0.59 * up, 0.67 + 0.33 * up + 0.055 * lag);
	float sink = smoothstep(0.40 - delay, 1.0 - 0.5 * delay, spent);
	expand.xz *= 1.0 - 0.53 * sink;
	VERTEX *= expand;
	// Chip lands on its ledge, slips down the bedding and seats. After
	// seating there is no hovering/bobbing stone and no scrolling pigment.
	float land = smoothstep(delay + 0.21, delay + 0.61, t);
	float rock = sin(TAU * land) * (1.0 - land) * up;
	VERTEX.x += sign(strata.x) * (0.025 + 0.012*UV2.y) * rock;
	VERTEX.y += (0.064 + 0.025*UV2.y) * lag + 0.019*rock;
	VERTEX.y -= 0.31 * (1.0 - up) + 0.014 * edge * push;
	VERTEX.y -= 0.12 * sink;
	NORMAL = normalize(NORMAL / expand);
}

float hash2(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.11369, 0.13787));
	q += dot(q, q.yzx + 19.19);
	return fract((q.x + q.y) * q.z);
}

float grain(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1, 0)), f.x),
		mix(hash2(i + vec2(0, 1)), hash2(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 st = vec2(strata.z + strata.x * 0.57, strata.y - strata.z * 0.17 + strata.x * 0.21);
	st.x += 0.73 * UV2.y;
	float flint = grain(st * 13.0);
	// Bedrock split into alternating carbon, silt and mica laminae. Their
	// dip changes at a chip boundary; within a chip it runs across the cut.
	float bedding = (st.y + (UV2.y-0.5)*0.19*st.x)*15.0 + 0.68*flint;
	float resolve = 1.0 - smoothstep(0.20, 0.55, fwidth(bedding));
	float stripe = 0.5 + 0.5*cos(TAU*bedding);
	float band = mix(0.5, stripe, resolve);
	float split = smoothstep(0.65, 0.97, stripe)*resolve;
	// Silhouette and the real split lip supply relief, not subpixel bump.
	float patina = smoothstep(0.47, 0.89, flint);
	float ledge = smoothstep(0.30, 0.47, UV.y) * (1.0 - smoothstep(0.50, 0.64, UV.y));
	if (spent > 0.69 + 0.30 * clamp(0.3 + 0.7 * flint - strata.y, 0.0, 1.0)) { discard; }
	if (bed_open < 0.014 || (impression && phase > 0.72 + 0.27 * clamp(flint + strata.y, 0.0, 1.0))) { discard; }
	vec3 stone = COLOR.rgb * (0.57 + 0.29*flint + 0.44*band - 0.24*split);
	stone = mix(stone, vec3(0.22, 0.18, 0.13), patina*0.32);
	float silt = (1.0-band)*(0.07+0.12*flint);
	float chalk = silt + ledge*(0.19+0.10*push);
	ALBEDO = mix(stone, vec3(0.52, 0.55, 0.53), chalk);
	ROUGHNESS = 0.94 - 0.13*flint - 0.09*ledge;
	SPECULAR = 0.24;
}

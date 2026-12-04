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
	vec3 n = normalize(NORMAL);
	vec2 st = vec2(strata.z + strata.x * 0.57, strata.y - strata.z * 0.17 + strata.x * 0.21);
	st.x += 0.73 * UV2.y;
	float flint = grain(st * 13.0);
	float fracture = grain(st * vec2(35, 17));
	// Bedrock split into alternating carbon, silt and mica laminae. Their
	// dip changes at a chip boundary; within a chip it runs across the cut.
	float bedding = (st.y + (UV2.y-0.5)*0.19*st.x)*28.0 + 0.62*fracture + 0.32*flint;
	float resolve = 1.0 - smoothstep(0.20, 0.55, fwidth(bedding));
	float stripe = 0.5 + 0.5*cos(TAU*bedding);
	float band = mix(0.5, stripe, resolve);
	float split = smoothstep(0.65, 0.97, stripe)*resolve;
	float folia = grain(vec2(9.0*st.x, 55.0*st.y + 1.7*fracture));
	float patina = smoothstep(0.41, 0.83, 0.74 * flint + 0.26 * fracture);
	float cleft = smoothstep(0.53, 0.69, folia) * smoothstep(0.16, 0.64, fracture);
	float flake = smoothstep(0.59, 0.76, flint + 0.18 * folia);
	// Screen derivatives of a metre-space relief: leave the pigment in
	// place and turn the normal on chipped faces as the real light moves.
	float height = 0.0029*folia - 0.0013*cleft + 0.0018*fracture;
	vec3 r1 = cross(dFdy(VERTEX), n), r2 = cross(n, dFdx(VERTEX));
	float det = dot(dFdx(VERTEX), r1);
	vec3 gradient = (r1*dFdx(height) + r2*dFdy(height) - 0.0019*resolve*(r1*dFdx(stripe) + r2*dFdy(stripe))) * sign(det);
	NORMAL = normalize(n * max(abs(det), 0.0000001) - gradient);
	if (spent > 0.69 + 0.30 * clamp(0.3 + 0.7 * flint - strata.y, 0.0, 1.0)) { discard; }
	if (bed_open < 0.014 || (impression && phase > 0.72 + 0.27 * clamp(flint + strata.y, 0.0, 1.0))) { discard; }
	vec3 stone = COLOR.rgb * (0.61 + 0.32*folia + 0.17*flint + 0.48*band - 0.31*split);
	stone = mix(stone, vec3(0.29, 0.21, 0.14), patina*0.42);
	float silt = (1.0-band)*(0.07+0.19*flake);
	float chalk = (silt + 0.12*push*smoothstep(0.32, 0.80, folia))*(1.0-patina);
	ALBEDO = mix(stone, vec3(0.60, 0.62, 0.57), chalk);
	ROUGHNESS = 0.95 - 0.19*flake - 0.07*silt;
	SPECULAR = 0.24;
}

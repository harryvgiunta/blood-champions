// A moving cut through three cloud banks. Depth offsets come from the local
// eye, not screen coordinates: the mouth stays fixed as the player walks past.
uniform sampler2D tempest : repeat_enable, filter_linear_mipmap;

vec2 spiral(vec2 p, float angle) {
	return cos(angle) * p + sin(angle) * vec2(-p.y, p.x);
}

vec3 thunderhead(vec2 p, vec3 eye, vec3 hue, float t, float seed) {
	vec2 sight = eye.xy / max(length(eye), 0.01);
	sight.y = -sight.y;
	float rim = length(p);
	vec2 q = p - sight * (0.28 - 0.23 * smoothstep(0.12, 1.18, rim));
	float r = length(q);
	// The far field turns fastest. Shear the next layer through its crests,
	// and let the near wisps curl back across the distant light.
	vec2 funnel = spiral(q, 2.26 * r - 0.28 * t + seed);
	vec4 deep = texture(tempest, funnel * 0.34 + vec2(0.027, 0.011) * t);
	vec2 current = spiral(mix(q, p, 0.43), 1.79*r - 0.16*t + 0.19*deep.r);
	vec4 middle = texture(tempest, current * 0.51 + vec2(0.28, -0.03*t + seed));
	vec2 wind = spiral(p, 1.5*rim + 0.08*t - 0.38*middle.r);
	vec4 near_cloud = texture(tempest, wind * 0.66 + vec2(0.033*t, 0.1));
	float core = smoothstep(0.27, 0.86, rim + 0.16*(middle.r-0.5));
	float cleft = length(p - vec2(0.0, 0.795));
	float bed = 0.13 + 0.87 * core * smoothstep(0.16, 0.43, cleft);
	float eddy = 0.5 + 0.5 * cos(10.5*r - 0.74*t + 3.7*deep.r + current.x*3.3);
	float density = deep.r * 0.29 + middle.r * 0.47 + near_cloud.r * 0.24;
	float lip = mix(deep.g, middle.g, 0.66) + 0.23 * (near_cloud.g - 0.5);
	float sky = (0.41 + 0.63*density + 0.21*eddy) * (0.27 + 0.84*lip);
	vec3 night = vec3(0.012, 0.014, 0.048) + hue*0.037;
	vec3 haze = mix(hue, vec3(0.34, 0.40, 0.92), 0.12);
	vec3 ice = mix(hue, vec3(0.91, 0.97, 1.0), 0.68);
	float lining = smoothstep(0.66, 1.01, sky) * (0.23 + 0.68*eddy);
	float mantle = smoothstep(0.03, 0.39, abs(rim - 0.78 + (density-0.5)*0.29));
	vec3 cloud = night + (haze * sky * (1.04 - 0.40 * mantle) + ice * lining * 0.64) * bed;
	// A moving sector of sheet lightning, not a full-frame flash. Outer
	// streaks backlight the smoke, with the dark eye reserved for the metal.
	float beat = pow(0.5 + 0.5 * sin(t*2.34 + seed*4.0), 5.0);
	vec2 arc = spiral(p, seed + 0.067*t + 0.04*middle.g);
	float spark = texture(tempest, 0.5 + arc * 0.344).a;
	float front = smoothstep(0.08, 0.82, dot(arc, vec2(cos(t*.84), sin(t*.84))));
	cloud += ice * (0.24 + front) * (spark*(0.51 + 1.15*beat) + 0.22*beat*lining) * bed;
	cloud += ice * (deep.b + middle.b * 1.25) * (0.48 + 0.85*eddy);
	return cloud * (1.0 - 0.65 * smoothstep(1.03, 1.44, rim));
}

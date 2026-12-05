shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, shadows_disabled;

// Only the optically thin parts: the booked danger strip, or one soft curl
// per *finished* casting. Keep both off the opaque casting's depth path.
uniform bool smoke = false;
uniform bool panel = false;
uniform float seconds = -1.0;
varying float close_amount;
varying vec3 local;

void vertex() {
	local = VERTEX;
	close_amount = INSTANCE_CUSTOM.y;
	if (smoke) {
		float s = close_amount;
		float a = s*2.4+1.35*VERTEX.y;
		VERTEX.xz = mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a))) * VERTEX.xz;
		VERTEX.xz *= (0.63+0.46*sin(PI*s))*(1.0-0.71*s);
		VERTEX.y = VERTEX.y*(0.4+0.52*sin(PI*s)) + 0.16*s;
	}
}

void fragment() {
	if (smoke) {
		float s = close_amount;
		float soft = abs(dot(normalize(NORMAL),VIEW));
		float curl = sin(local.y*12.0+s*3.0+2.5*cos(local.z*8.0-local.x*4.0));
		ALBEDO = mix(vec3(0.073,0.095,0.125),vec3(0.36,0.31,0.32),0.35+0.25*curl+0.17*soft);
		ALPHA = 0.56 * sin(PI*s) * smoothstep(0.02,0.7,soft) * (0.72+0.28*curl);
	} else {
		// Scribe the two boundaries INSIDE the booked strip. Its faint tint
		// joins them without painting over the people or dirt between them.
		float booked = mix(UV2.x, UV2.y, UV.x);
		float passed = seconds - booked;
		if (passed >= 0.18) { discard; }
		float across = abs(UV.y * 2.0 - 1.0);
		bool cap = UV2.x == UV2.y;
		// Triangle fan: the hub has UV (0,0); both rim vertices have
		// U + V/2 == 1. A gate's shallow rectangular end is all edge.
		float rim = cap ? (panel ? 1.0 : UV.x + 0.5*UV.y) : across;
		float backing = smoothstep(0.66,0.80,rim);
		float silver = smoothstep(0.82,0.93,rim);
		// A dark-backed continuous rail on the outgoing leg, notched foil
		// on the return. The nibs point toward increasing *knot time*.
		float pitch = booked * 6.0;
		if (!cap && COLOR.r > COLOR.g) {
			silver *= 0.18 + 0.82*smoothstep(0.08,0.22,abs(fract(pitch)-0.5));
		}
		float nib = cap ? 0.0 : (1.0-smoothstep(0.04,0.14,abs(fract(pitch+across*0.52)-0.5)))
			* (1.0-smoothstep(0.32,0.52,across));
		float foil = max(silver,nib);
		float cross_light = step(0.0,passed)*(1.0-smoothstep(0.02,0.18,passed));
		ALBEDO = mix(mix(COLOR.rgb,vec3(0.055,0.080,0.10),backing),COLOR.rgb,foil);
		ALBEDO = mix(ALBEDO,vec3(0.98,0.90,0.69),cross_light);
		ALPHA = (0.075 + 0.54*max(backing,nib) + 0.19*foil + 0.18*cross_light)
			* (1.0-smoothstep(0.05,0.18,passed));
	}
}

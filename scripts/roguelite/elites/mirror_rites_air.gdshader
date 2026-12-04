shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, shadows_disabled;

// Only the optically thin parts: the booked danger strip, or one soft curl
// per *finished* casting. Keep both off the opaque casting's depth path.
uniform bool smoke = false;
uniform float seconds = -1.0;
uniform float tile_close = -1.0;
varying float close_amount;
varying vec3 local;

void vertex() {
	local = VERTEX;
	close_amount = (tile_close < 0.0) ? INSTANCE_CUSTOM.y : tile_close;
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
		// UV2 carries the two actual knot times, also on clipped routes.
		float ahead = mix(UV2.x, UV2.y, UV.x)-seconds;
		float lead = 1.0-smoothstep(0.04,0.73,abs(ahead));
		float flank = smoothstep(0.5,1.0,abs(UV.y*2.0-1.0));
		float wash = 0.5+0.5*cos(ahead*9.0);
		ALBEDO = mix(COLOR.rgb, vec3(0.98,0.68,0.41),lead);
		ALPHA = (0.16 + 0.22*flank + 0.08*wash + 0.19*lead)*smoothstep(-0.26,-0.05,ahead);
	}
}

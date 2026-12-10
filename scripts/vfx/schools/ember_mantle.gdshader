shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform int beat = 0; // staff gather / staff release / investiture / settled ward
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec3 staff_local = vec3(-0.48, 1.93, -0.41);
// Oxide in the valleys, russet enamel on the crest, bright unoxidised cut edges.
uniform vec4 oxide : source_color = vec4(0.20, 0.088, 0.105, 1.0);
uniform vec4 enamel : source_color = vec4(0.74, 0.20, 0.055, 1.0);
uniform vec4 copper : source_color = vec4(0.76, 0.405, 0.238, 1.0);
uniform vec4 gilding : source_color = vec4(1.0, 0.71, 0.295, 1.0);
varying float travel;

vec2 turn(vec2 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(v.x*c - v.y*s, v.x*s + v.y*c);
}

void vertex() {
	float side = COLOR.g*2.0 - 1.0;
	float fire = COLOR.r;
	float p = clamp((phase - UV2.x) / (1.0 - UV2.x), 0.0, 1.0);
	travel = p;
	float wave = sin(TIME*2.1 + UV2.y*7.0 - UV.x*4.0);
	if (beat == 0 || beat == 1) {
		float grip = beat == 0 ? smoothstep(0.02, 0.90, p) : 1.0 - smoothstep(0.05, 0.89, p);
		float angle = side*(0.21 + (1.0-grip)*(1.1 + UV2.y*0.27));
		VERTEX.xz = turn(VERTEX.xz, angle);
		NORMAL.xz = turn(NORMAL.xz, angle);
		VERTEX.xz *= mix(1.32, 0.74, grip);
		VERTEX.x += side*(1.0-grip)*0.29;
		VERTEX.y += (1.0-grip)*(0.1 - UV2.y*0.34) + (beat == 1 ? p*p*0.22 : 0.0);
	} else if (beat == 2) {
		// First the two bundles lift clear, showing the copper reverse. Then
		// their roots catch at the shoulders; the heavier tips roll over last.
		vec3 hinge = vec3(side*0.235, 1.56, 0.025);
		float seat = smoothstep(0.025, 0.55, p);
		float fold = smoothstep(0.15 + UV.x*0.085, 0.61 + UV.x*0.105, p);
		float angle = side*(1.92*(1.0-fold) - 0.085*sin(PI*clamp((p-0.56)/0.20, 0.0, 1.0)));
		vec3 sheet = VERTEX - hinge;
		sheet.xy = turn(sheet.xy, angle);
		NORMAL.xy = turn(NORMAL.xy, angle);
		float bank = -0.76*(1.0-fold);
		sheet.yz = turn(sheet.yz, bank);
		NORMAL.yz = turn(NORMAL.yz, bank);
		vec3 arc = vec3(side*0.32, 0.22, -0.18)*sin(PI*seat);
		VERTEX = mix(staff_local, hinge, seat) + arc + sheet*mix(0.30, 1.0, seat);
	}
	// A little free play at the tips; the brass roots remain firmly seated.
	VERTEX += NORMAL*wave*UV.x*UV.x*(0.009 + fire*0.011);
}

void fragment() {
	float u = UV.x;
	float v = UV.y*2.0 - 1.0;
	float flank = abs(v);
	float fire = COLOR.r;
	// Burn down the die-cut edges instead of fading a translucent second
	// suit of armour across the permanent one. No alpha sorting of plates.
	float etch = 0.5 + 0.5*sin(31.0*u + 7.0*v + UV2.y*8.0);
	float edge_order = 0.38*(1.0-u) + 0.36*(1.0-flank) + 0.16*etch + 0.10*UV2.y;
	if (beat == 0 && phase < (1.0-u)*0.12 + UV2.x) { discard; }
	float retreat = beat == 2 ? (phase-0.68)/0.32 : (beat == 1 ? (phase-0.52)/0.48 : -1.0);
	if (retreat > edge_order) { discard; }

	// Swept punched ribs are broad enough to survive a shoulder camera.
	// fwidth averages the fine hammer marks rather than shimmering at range.
	float rib_pos = 5.0*u - 0.71*flank - 0.15*v*v + 0.065*sin(9.0*u + UV2.y*6.0);
	float relief = cos(TAU*rib_pos)*clamp(1.0 - fwidth(rib_pos)*1.7, 0.0, 1.0);
	float chisel = smoothstep(0.48, 0.94, relief);
	float keel = 1.0-smoothstep(0.035, 0.115, flank);
	float rim = smoothstep(0.77, 0.96, flank);
	// Stamped brass stud at the root, with a dark socket, not random sparks.
	float bezel = length(vec2((u-0.205)*8.0, v*1.9));
	float stud = 1.0-smoothstep(0.25, 0.36, bezel);
	float socket = 1.0-smoothstep(0.38, 0.51, bezel);
	vec3 pigment = mix(oxide.rgb, enamel.rgb, clamp(0.22 + 0.39*(1.0-flank) + 0.24*relief + UV2.y*0.12, 0.0, 1.0));
	pigment = mix(pigment, oxide.rgb*0.6, socket);
	pigment = mix(pigment, gilding.rgb, max(stud, max(rim*0.69, keel*0.82)));
	float brushed = 0.0;
	if (!FRONT_FACING) {
		brushed = 1.0;
		pigment = mix(oxide.rgb, copper.rgb, 0.39 + 0.34*relief + 0.24*chisel);
		pigment = mix(pigment, gilding.rgb, max(rim*0.58, keel*0.26));
	}
	float tide = 0.5 + 0.5*sin(TAU*(u*1.26 - TIME*0.40) + UV2.y*7.0);
	float ignition = beat == 2 ? sin(PI*travel) : (beat == 0 ? travel : 0.0);
	vec3 heat = vec3(1.0, 0.245, 0.026);
	float inlay = keel*(0.20 + tide*0.16) + rim*(0.06 + ignition*0.22);
	inlay *= 1.0 - 0.56*brushed;
	inlay += retreat > -0.01 ? (1.0-smoothstep(0.0, 0.09, edge_order-retreat))*0.90 : 0.0;
	ALBEDO = pigment;
	EMISSION = pigment*0.19 + heat*inlay;
	METALLIC = mix(0.46, 0.69, brushed);
	ROUGHNESS = clamp(0.44 - 0.13*keel - chisel*0.09, 0.19, 0.52);
	if (fire > 0.5) {
		vec3 tongue = mix(heat, vec3(1.0, 0.79, 0.37), (1.0-flank)*(0.32 + 0.63*tide));
		ALBEDO = tongue;
		EMISSION = tongue*(0.60 + 0.62*tide + 0.32*ignition);
		ROUGHNESS = 0.42;
		METALLIC = 0.0;
	}
}

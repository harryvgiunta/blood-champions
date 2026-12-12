shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;

uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform float shaft_length = 1.30;
uniform vec3 cast_axis = vec3(0.0,0.0,-1.0);
uniform bool loaded = false;
uniform vec4 peat : source_color = vec4(.063,.19,.16,1.0);
uniform vec4 malachite : source_color = vec4(.13,.63,.24,1.0);
uniform vec4 shoal : source_color = vec4(.51,.82,.36,1.0);
uniform vec4 copper : source_color = vec4(.78,.43,.23,1.0);
uniform vec4 straw : source_color = vec4(.96,.72,.45,1.0);
uniform vec4 spume : source_color = vec4(.87,.95,.81,1.0);
varying float part;
varying float station;
varying float wet_edge;
varying float pressure;

void vertex() {
	part = UV2.x; // sheet, reed blade, copper midrib, split foam
	station = -VERTEX.z;
	wet_edge = UV2.y + UV.y / 3.0;
	float lead = smoothstep(0.0,.27,phase - .11*station);
	float drain = smoothstep(.42,.94,phase - .08*(1.0-station));
	pressure = loaded ? .36 + .39*smoothstep(.02,.64,phase) : .25 + .75*lead*(1.0-drain);
	if (part > 2.5) {
		// Start partway up the shaft. The divided nose sweeps to its actual
		// end, turns in at the outer lip, then draws back into the seam.
		float crest = smoothstep(0.0,.44,phase);
		float retrace = smoothstep(.47,.97,phase);
		VERTEX.z += .43*(1.0-crest) + .34*retrace;
		VERTEX.xy *= .24 + .76*crest*(1.0-.91*retrace);
	} else {
		// Wet lips peel up after the ribs. Strain peaks near the working end;
		// keep the bed of the wake split so the real steel stays visible.
		float wave = sin(3.14159*lead) * sin(3.14159*station);
		VERTEX.x *= pressure;
		VERTEX.y *= .30 + .70*pressure;
		VERTEX.y += (.020 + .031*abs(VERTEX.x))*wave;
	}
	VERTEX.z *= shaft_length;
	// The sampled shaft may be canted; the short forward impulse still
	// follows the cast, not the shaft's rotation or the distance to aim.
	float impulse = loaded ? .027*lead : .22*lead*(1.0-drain);
	VERTEX += cast_axis * (impulse * smoothstep(.06,.99,station));
}

void fragment() {
	vec3 dye;
	float opacity;
	if (part < .5) {
		// Channels drawn in the sheet run back from the wet, curling lip.
		float ripple = sin(17.0*station - 8.0*phase + 5.0*wet_edge + 1.3*sin(8.0*station));
		float meniscus = smoothstep(.61,.79,wet_edge)*(1.0-smoothstep(.82,.97,wet_edge));
		dye = mix(peat.rgb,malachite.rgb,.23 + .38*wet_edge + .14*ripple);
		dye = mix(dye,shoal.rgb,meniscus*(.48+.34*ripple));
		opacity = .39 + .24*wet_edge + .15*meniscus;
	} else if (part < 1.5) {
		float keel = 1.0-smoothstep(.04,.30,abs(UV.y-.25));
		dye = mix(peat.rgb,malachite.rgb,.22+.68*keel);
		dye = mix(dye,copper.rgb,.57*smoothstep(.46,.96,UV.x));
		opacity = .96;
	} else if (part < 2.5) {
		dye = mix(copper.rgb,straw.rgb,.48+.38*sin(15.0*UV.x - 5.0*phase));
		opacity = .97;
	} else {
		float lace = sin(21.0*UV.x + 4.5*UV.y);
		dye = mix(shoal.rgb,spume.rgb,.65+.31*lace);
		opacity = .98 - .54*smoothstep(.57,.99,UV.x)*smoothstep(.1,.8,lace);
	}
	float retreat = loaded ? smoothstep(.74,1.0,phase) :
		smoothstep(.67+.11*station,.92+.07*station,phase);
	ALBEDO = dye;
	ALPHA = opacity*(1.0-retreat);
}

shader_type spatial;
render_mode cull_back, shadows_disabled;

// One opaque pass. UV2.x selects a casting process, y its fixed variation.
// No screen reads, transparent shells, spawned lights or absolute TIME.
uniform float seconds = 0.0;
uniform float volley = 0.0;
uniform bool contact_hot = false;
uniform float fall_height = 3.5;
uniform vec2 swing = vec2(0.0);
varying vec3 stock;
varying vec3 skin_normal;

vec2 rain_clock(float seed) {
	return vec2(0.18 * fract(seed*7.13),0.42 + 0.092*seed);
}

vec2 rock_on_pin(vec2 yz, float angle) {
	float s = sin(angle), c = cos(angle);
	return vec2(c*yz.x-s*yz.y,s*yz.x+c*yz.y);
}

void vertex() {
	stock = VERTEX;
	float medium = UV2.x;
	float seed = UV2.y;
	if (medium == 1.0) {
		// The crests slide along the fault. Roots stay pinned; the return
		// stroke reaches the overhang later than the incandescent foot.
		float beat = stock.x*5.6 + stock.y*2.4 - 6.2*seconds + seed*5.0;
		float curl = sin(beat + 0.64*sin(stock.x*6.2-3.2*seconds));
		VERTEX.z += stock.y * (0.090*curl + 0.026*cos(beat*1.9));
		VERTEX.x += stock.y * 0.065*sin(beat-1.2);
		VERTEX.y += stock.y * 0.105*curl;
	} else if (medium == 2.0) {
		vec3 flow = stock*3.2 + vec3(-0.74,0.43,0.65)*seconds;
		float fold = sin(flow.x+0.83*sin(flow.z))*cos(flow.y+0.64*sin(flow.x));
		VERTEX += NORMAL*(0.071*fold) + vec3(0.013,0.027,0.034)*sin(flow.z+flow.x);
	} else if (medium == 3.0) {
		vec2 clock = rain_clock(seed);
		// Outside its flight all vertices coincide: no invisible drop fragments.
		if (volley < clock.x || volley >= clock.y) {
			VERTEX = vec3(0.0);
		} else {
			float fall = (volley-clock.x)/(clock.y-clock.x);
			float left = 1.0 - fall*fall;
			VERTEX.z -= (stock.z*0.50+0.28)*left;
			VERTEX.x *= 1.0-0.13*left;
			VERTEX.y = fall_height*left + stock.y*(0.62+0.72*fall)*min(1.0,fall_height*2.1);
		}
	} else if (medium == 4.0) {
		float after = (volley-rain_clock(seed).y)/0.16;
		if (after < 0.0 || after >= 1.0) {
			VERTEX = vec3(0.0);
		} else {
			float kick = sin(3.141593*pow(after,0.64));
			VERTEX.y = 0.014 + stock.y*(0.11+1.22*kick) - smoothstep(0.73,1.0,after)*0.053;
		}
	} else if (medium == 7.0 || medium == 8.0) {
		float angle = medium == 7.0 ? swing.x : swing.y;
		vec2 pivot = vec2(medium == 7.0 ? 2.07 : 1.78,0.0);
		VERTEX.yz = pivot + rock_on_pin(stock.yz-pivot,angle);
		NORMAL.yz = rock_on_pin(NORMAL.yz,angle);
	} else if (medium == 10.0) {
		float draw = 0.5 + 0.5*sin(4.3*seconds+4.4*seed+2.4*stock.x);
		VERTEX.xz *= 1.0 - 0.031*draw - 0.10*abs(swing.y);
		VERTEX.y *= 0.82 + 0.38*draw;
	} else if (medium == 12.0) {
		// The segment stretches along X, but its endcaps are measured in metres.
		float endpoint = clamp(stock.x,-1.0,1.0);
		VERTEX.x = endpoint + (stock.x-endpoint)/max(length(MODEL_MATRIX[0].xz),0.001);
	}
	skin_normal = NORMAL;
}

void fragment() {
	float medium = floor(UV2.x+0.5);
	float seed = UV2.y;
	vec3 n = normalize(skin_normal);
	vec3 base = COLOR.rgb;
	vec3 glow = vec3(0.0);
	float rough = 0.64;
	float metal = 0.14;
	if (medium == 1.0) {
		float lift = stock.y*8.1 - seconds*6.1;
		float fold = sin(stock.x*10.5+0.80*sin(lift*0.71) + stock.z*4.0);
		float cell = 0.5+0.5*sin(lift+1.9*fold+seed*4.1);
		float cavity = smoothstep(0.02,0.95,-n.y) * smoothstep(0.24,0.60,stock.y);
		float crust = smoothstep(0.48,1.15,stock.y+0.17*fold) * (0.28+0.60*cell);
		float core = clamp(0.90-0.38*stock.y+0.20*fold+0.18*cell-0.78*crust,0.0,1.0);
		vec3 ember = mix(vec3(0.38,0.068,0.047),vec3(1.0,0.39,0.053),smoothstep(0.04,0.68,core));
		ember = mix(ember,vec3(1.0,0.76,0.26),smoothstep(0.67,0.98,core));
		base = mix(ember,vec3(0.16,0.090,0.13),max(cavity*0.83,crust*0.67));
		if (contact_hot) {
			glow = base * (0.17+0.42*core)*(1.0-cavity*0.86);
		} else {
			base = mix(vec3(0.11,0.063,0.071),vec3(0.39,0.17,0.085),core);
			glow = base*0.09;
		}
		rough = 0.94; metal = 0.0;
	} else if (medium == 2.0) {
		vec3 q = stock*3.7+vec3(-0.74,0.43,0.65)*seconds;
		float seam = sin(q.x+0.75*cos(q.z-q.y));
		float mist = 0.5+0.5*cos(q.z*1.7+2.2*seam);
		float shelf = smoothstep(-0.50,0.60,0.69*n.y+0.42*stock.y+0.20*seam);
		base = mix(vec3(0.135,0.12,0.20),vec3(0.47,0.47,0.39),shelf);
		base += vec3(0.084,0.12,0.028)*mist*(1.0-shelf) + vec3(0.064)*mist*shelf;
		glow = mix(vec3(0.036,0.027,0.060),vec3(0.065,0.066,0.031),shelf);
		rough = 1.0; metal = 0.0;
	} else if (medium == 3.0 || medium == 4.0) {
		float body = 0.48+0.38*n.y+0.16*n.z;
		base = mix(vec3(0.20,0.34,0.10),vec3(0.80,0.89,0.31),clamp(body,0.0,1.0));
		glow = base*(medium == 3.0 ? 0.24 : 0.13);
		rough = 0.25; metal = 0.03;
	} else if (medium == 5.0) {
		// Fracture planes shear through the casting; the glow is confined to
		// the recessed seam. The remaining rind is rough, cool and opaque.
		float plane = stock.y*2.78 + stock.z*1.37 + stock.x*0.71 + seed*3.1;
		float bend = 0.36*abs(sin(stock.z*5.7-stock.x*3.2))+0.14*abs(sin(stock.y*5.0+stock.z*1.3));
		float vein = abs(fract(plane+bend)-0.5);
		float fissure = (1.0-smoothstep(0.015,0.047,vein)) * smoothstep(-0.46,0.50,cos(4.1*stock.z+seed*6.2)) * (1.0-0.52*max(n.y,0.0));
		base *= 0.97+0.10*n.y;
		base = mix(base,contact_hot ? vec3(0.80,0.31,0.12) : vec3(0.47,0.24,0.14),fissure*0.84);
		glow = vec3(0.48,0.108,0.018)*fissure*(contact_hot ? 1.0 : 0.16);
		rough = 0.92; metal = 0.015;
	} else if (medium == 6.0) {
		float skin = smoothstep(-0.2,0.85,sin(stock.z*9.2+2.0*sin(stock.x*5.2)-seconds*1.8));
		base = contact_hot ? mix(vec3(0.92,0.47,0.095),vec3(0.50,0.12,0.055),skin*0.66)
			: mix(vec3(0.39,0.19,0.105),vec3(0.19,0.10,0.092),skin);
		glow = base*(contact_hot ? 0.49 : 0.11); rough = 0.73; metal = 0.0;
	} else if (medium == 7.0) {
		float lip = 1.0-smoothstep(0.05,0.12,abs(stock.y-0.817));
		float bead = 1.0-smoothstep(0.017,0.05,abs(stock.y-1.535));
		base = mix(vec3(0.235,0.204,0.225),vec3(0.64,0.43,0.25),max(lip,bead*0.8));
		glow = base*0.11; metal = 0.58; rough = 0.53;
	} else if (medium == 9.0) {
		float crest = smoothstep(0.12,0.23,stock.y);
		base = mix(vec3(0.17,0.105,0.12),vec3(0.91,0.73,0.47),crest);
		glow = base*(0.05+0.24*crest); rough = 0.84;
	} else if (medium == 10.0) {
		float draft = 0.5+0.5*cos(2.0*stock.x-3.8*seconds+seed*5.0);
		glow = base*(0.17+0.19*draft); rough = 0.85;
	} else if (medium == 11.0) {
		float face = smoothstep(0.11,0.34,stock.x);
		base *= 0.80+0.16*n.y;
		if (contact_hot) {
			base = mix(base,vec3(0.97,0.66,0.25),face);
			glow = base*face*0.36;
		}
		rough = 0.59; metal = 0.0;
	} else if (medium == 12.0) {
		// Stoked bank: light the exposed clinker course, not its entire roof.
		float belt = smoothstep(0.033,0.072,stock.y)*(1.0-smoothstep(0.10,0.135,stock.y));
		base = mix(vec3(0.16,0.11,0.12),contact_hot ? vec3(1.0,0.57,0.15) : vec3(0.64,0.35,0.18),belt);
		glow = base*belt*(contact_hot ? 0.45 : 0.12);
		rough = 0.90; metal = 0.0;
	} else if (medium == 13.0) {
		// Keep a dark wet toe below the lime crest even in bright terrain light.
		float foam = smoothstep(0.061,0.135,stock.y);
		float landing = seconds < 0.0 ? 0.0 : smoothstep(rain_clock(0.0).y-0.025,rain_clock(0.0).y,volley)
			* (1.0-smoothstep(rain_clock(1.0).y,rain_clock(1.0).y+0.05,volley));
		base = mix(vec3(0.105,0.15,0.073),mix(vec3(0.55,0.67,0.24),vec3(0.80,0.88,0.36),landing),foam);
		glow = base*foam*(0.13+0.20*landing);
		rough = 0.43; metal = 0.0;
	}
	ALBEDO = base;
	EMISSION = glow;
	ROUGHNESS = rough;
	METALLIC = metal;
}

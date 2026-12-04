shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Opaque glass enamel around a recessed incandescent interior. Both write
// depth. No screen read, transparency sort, glow dependency or light node.
uniform int beat = 2; // gather, release heel, flight, paid contact, wall, burst
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 smoke : source_color = vec4(.105, .070, .104, 1.0);
uniform vec4 garnet : source_color = vec4(.56, .126, .063, 1.0);
uniform vec4 honey : source_color = vec4(.98, .37, .083, 1.0);
uniform vec4 gold : source_color = vec4(1.0, .822, .424, 1.0);

varying vec3 stock;
varying float finish;
varying float piece;

vec2 turn(vec2 v, float a) {
	float s = sin(a);
	float c = cos(a);
	return vec2(c*v.x - s*v.y, s*v.x + c*v.y);
}

void vertex() {
	stock = VERTEX;
	finish = UV2.y;
	piece = UV2.x;
	float p = phase;
	if (beat <= 2) {
		float breadth;
		float pull;
		float shift;
		float roll;
		float shear;
		if (beat == 0) {
			// A short soft gob swells, fattens at the heel, then cinches in as
			// the front turns against it. One mould, not orbiting pieces.
			float swell = smoothstep(0.0, .45, p);
			float wind = smoothstep(.17, .91, p);
			breadth = .67 + .55*swell - .25*wind;
			pull = .24 + .11*swell - .06*wind;
			shift = .20 - .065*wind;
			roll = .22 - 1.70*wind;
			shear = -.85*wind;
		} else if (beat == 1) {
			// Only the pontil heel remains at the staff. Curl it back into
			// the socket while the real projectile takes the drawn point.
			float recoil = 1.0 - pow(1.0-p, 3.0);
			float left = 1.0 - .98*smoothstep(.16, 1.0, p);
			breadth = (.97 + .17*sin(PI*recoil))*left;
			pull = .29*(1.0 - .44*recoil)*left;
			shift = .135*left;
			roll = -1.48 + 1.45*recoil;
			shear = -.85*(1.0-recoil);
		} else {
			float fire = 1.0 - pow(1.0-p, 4.0);
			float ringdown = sin(p*9.0)*exp(-p*5.0);
			pull = .29 + .71*fire + .16*ringdown;
			shift = .135*(1.0-fire);
			breadth = .97 + .03*fire - .16*ringdown;
			roll = -1.48 + 4.17*fire + .53*ringdown;
			shear = -.85*(1.0-fire) + .88*ringdown;
		}
		float twist = roll + (stock.y + .65)*shear;
		// Inverse-transpose of the axial draw and torsion; a specular
		// reflection actually rolls across the lip instead of sticking.
		NORMAL.y = (NORMAL.y - shear*dot(NORMAL.xz, vec2(-stock.z,stock.x))) / pull;
		NORMAL.xz = turn(NORMAL.xz, twist) / breadth;
		NORMAL = normalize(NORMAL);
		VERTEX.xz = breadth*turn(stock.xz, twist);
		VERTEX.y = stock.y*pull + shift;
	} else {
		float q = smoothstep(.018*piece, .86 + .023*piece, p);
		float moving = step(.5, piece);
		float loose = 1.0 - (1.0-q)*(1.0-q);
		float settle = 1.0 - .98*smoothstep(.65 - piece*.015, 1.0, p);
		float tilt = moving * (.35 + piece*.28) * sin(PI*q);
		float yaw = moving * loose * (.3 + .23*piece);
		VERTEX.yz = turn(VERTEX.yz, tilt);
		NORMAL.yz = turn(NORMAL.yz, tilt);
		VERTEX.xz = turn(VERTEX.xz, yaw);
		NORMAL.xz = turn(NORMAL.xz, yaw);
		VERTEX *= (.70 + .30*loose)*settle;
		float bearing = .56 + 2.19*piece + .74*sin(2.63*piece);
		vec2 tangent = vec2(cos(bearing),sin(bearing));
		float extent = beat == 5 ? .80 : (beat == 4 ? .39 : .115);
		float travel = extent * piece/(piece+1.55);
		float outward = beat == 3 ? .12 : (beat == 4 ? .17 : .26);
		// The local Y is the actual struck normal. A wall strike drops
		// across the wall while a floor strike runs out along the floor.
		vec3 down = normalize(transpose(mat3(MODEL_MATRIX))*vec3(0.0,-1.0,0.0));
		float fall = (beat == 3 ? .13 : (beat == 5 ? .31 : .29))*q*q;
		VERTEX.xz += tangent * travel * (.10 + .90*loose) + down.xz*fall*moving;
		VERTEX.y += (.012 + .027*moving)*settle + moving*max(0.0, outward*loose + down.y*fall);
	}
}

void fragment() {
	vec3 n = normalize(NORMAL);
	float chord = clamp(dot(n, VIEW), 0.0, 1.0);
	float u = clamp((stock.y + 1.25)/1.525, 0.0, 1.0);
	float clock = beat == 2 ? phase*.75 + TIME*.24 : phase*.65;
	// Two soft heat fronts advect along the pull. Leave the thicker
	// clotted heel wine-dark and let the thin cut transmit amber light.
	float flow = .5 + .5*sin(9.0*u - 4.6*clock + stock.x*7.0 + .76*sin(4.1*u + stock.z*8.0));
	float clot = (1.0-smoothstep(.04, .36, u)) * (.62 + .38*flow);
	float warm = .28 + .60*flow - .30*clot;
	float heat = smoothstep(.30, .88, finish);
	float trans = exp2(-chord*(2.7 + 1.7*clot));
	if (beat > 2) {
		warm = .77 - .42*phase + .12*cos(piece*3.7);
		heat *= 1.0 - .94*smoothstep(.12, .85, phase);
	} else if (beat == 1) {
		heat *= 1.0 - .92*smoothstep(.1, .80, phase);
	} else if (beat == 0) {
		heat *= .50 + .50*smoothstep(.06, .84, phase);
	}
	vec3 skin = mix(smoke.rgb, garnet.rgb, .14 + .49*trans + .12*warm);
	vec3 interior = mix(honey.rgb, gold.rgb, clamp(warm,0.0,1.0));
	interior = mix(interior, garnet.rgb, clot*.62);
	ALBEDO = mix(skin, interior, heat*.89);
	ROUGHNESS = .148 + .09*clot + .078*flow + .16*heat;
	SPECULAR = .70;
	METALLIC = 0.0;
	// Sky slit and warm ground return sampled from the reflected world ray,
	// not painted stripes. Scene lights still supply direct GGX highlights.
	vec3 r = mat3(INV_VIEW_MATRIX)*reflect(-VIEW, n);
	float sky = smoothstep(.24,.72,r.y) * (.30 + .70*smoothstep(-.2,.75,r.x));
	float furnace = smoothstep(.48,.96,dot(r,vec3(-.62,-.51,.596)));
	vec3 reflected = vec3(.23,.31,.44)*sky + vec3(.31,.14,.062)*furnace;
	EMISSION = interior*heat*(.32 + .49*warm)*(1.0 - clot*.42)
		+ reflected*(.27 + .53*trans)*(1.0 - .52*heat);
}

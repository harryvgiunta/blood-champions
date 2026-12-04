shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Opaque ruby glass. Sample two depths of a folded internal stria through
// a bent ray, not the scene colour. No transparent shell or reflection pass.
uniform int beat = 2; // gather, release heel, flight, paid contact, wall, burst
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform float flight_seconds = 0.0;
uniform vec4 wine : source_color = vec4(.21, .038, .086, 1.0);
uniform vec4 ruby : source_color = vec4(.77, .068, .16, 1.0);
uniform vec4 carnelian : source_color = vec4(.96, .225, .124, 1.0);
uniform vec4 apricot : source_color = vec4(1.0, .59, .31, 1.0);

varying vec3 stock;
varying float finish;
varying float piece;
varying vec3 along_view;
varying vec3 across_view;

vec2 turn(vec2 v, float a) {
	float s = sin(a);
	float c = cos(a);
	return vec2(c*v.x - s*v.y, s*v.x + c*v.y);
}

void vertex() {
	stock = VERTEX;
	finish = UV2.y;
	piece = UV2.x;
	float p = beat == 2 ? clamp(flight_seconds / .36, 0.0, 1.0) : phase;
	if (beat <= 2) {
		float breadth;
		float pull;
		float shift;
		float roll;
		float shear;
		if (beat == 0) {
			// Accumulate a gob at the socket, then pour its nose forward.
			// The last pose is also the first pose of both release pieces.
			float load = smoothstep(.0, .47, p);
			float pour = smoothstep(.33, 1.0, p);
			breadth = .65 + .49*load - .22*pour;
			pull = .16 + .08*load + .14*pour;
			shift = .015 + .19*pour;
			roll = -.24 - .98*pour;
			shear = -.44*pour;
		} else if (beat == 1) {
			// Only the pontil heel remains at the staff. Curl it back into
			// the socket while the real projectile takes the drawn point.
			float recoil = 1.0 - pow(1.0-p, 3.0);
			float left = 1.0 - .98*smoothstep(.16, 1.0, p);
			breadth = (.92 + .12*sin(PI*recoil))*left;
			pull = .38*(1.0 - .44*recoil)*left;
			shift = .205*left;
			roll = -1.22 + .91*recoil;
			shear = -.44*(1.0-recoil);
		} else {
			float fire = 1.0 - pow(1.0-p, 4.0);
			float ringdown = sin(p*9.0)*exp(-p*5.0);
			pull = .38 + .62*fire + .10*ringdown;
			// Once drawn, the point coincides with the simulated ray origin.
			shift = mix(.205, -.275, fire);
			breadth = .92 + .08*fire - .11*ringdown;
			roll = -1.22 + 2.78*fire + .34*ringdown;
			// Torsion reaches the raised front first; the viscous heel unwinds last.
			shear = -.44*(1.0-fire) + .55*ringdown + 1.20*fire*(1.0-p);
		}
		float twist = roll + (stock.y + .65)*shear;
		// Inverse-transpose of the axial draw and torsion; a specular
		// reflection actually rolls across the lip instead of sticking.
		NORMAL.y = (NORMAL.y - shear*dot(NORMAL.xz, vec2(-stock.z,stock.x))) / pull;
		NORMAL.xz = turn(NORMAL.xz, twist) / breadth;
		NORMAL = normalize(NORMAL);
		VERTEX.xz = breadth*turn(stock.xz, twist);
		VERTEX.y = stock.y*pull + shift;
		// Axes in the same space as the fragment view vector, including roll.
		vec2 cheek = turn(vec2(1.0, 0.0), twist);
		across_view = normalize(mat3(MODELVIEW_MATRIX)*vec3(cheek.x, 0.0, cheek.y));
		along_view = normalize(MODELVIEW_MATRIX[1].xyz);
	} else {
		// Launch in the receipt's tangent frame. Gravity is metres per
		// second squared in WORLD space, not that frame's negative normal.
		float unit = max(length(MODEL_MATRIX[1].xyz), .001);
		vec3 down = -vec3(MODEL_MATRIX[0].y, MODEL_MATRIX[1].y, MODEL_MATRIX[2].y) / unit;
		float paid = beat == 3 ? 1.0 : 0.0;
		float life = beat == 5 ? .78 : .44;
		float t = max(0.0, p*life - piece*.008);
		// Airborne slivers disappear before they can describe a false area
		// hit. Only the embedded heavy heel (piece 0) holds the full clock.
		float air = (beat == 5 ? .27 : mix(.255,.205,paid)) * min(1.0, sqrt(unit));
		float q = clamp(t / air, 0.0, 1.0);
		float loose = step(.5, piece);
		float left = 1.0 - smoothstep(.60, 1.0, mix(p, q, loose));
		float tilt = loose*(.32 + .31*piece)*q;
		float yaw = loose*(.26 + .19*piece)*q;
		VERTEX.yz = turn(VERTEX.yz, tilt);
		NORMAL.yz = turn(NORMAL.yz, tilt);
		VERTEX.xz = turn(VERTEX.xz, yaw);
		NORMAL.xz = turn(NORMAL.xz, yaw);
		VERTEX *= left;
		float bearing = .56 + 2.19*piece + .74*sin(2.63*piece);
		float reach = beat == 5 ? .56 : mix(.31,.095,paid);
		vec3 centre = vec3(cos(bearing)*reach, .11 + .022*piece, sin(bearing)*reach) * q;
		centre += down * (4.90 * (q*air)*(q*air) / unit);
		// Constrain only penetration through the known contact plane. A chip
		// slides down a wall, drops away from a ceiling, settles on a floor.
		centre.y = max(0.0, centre.y);
		VERTEX += loose*centre;
		VERTEX.y += (.012 + .016*loose)*left;
	}
}

void fragment() {
	vec3 n = normalize(NORMAL);
	float facing = clamp(dot(n, VIEW), 0.0, 1.0);
	float rim = (1.0-facing)*(1.0-facing);
	vec3 pigment;
	vec3 light_in_glass;
	float rough;
	if (beat <= 2) {
		float u = clamp((stock.y + 1.25)/1.525, 0.0, 1.0);
		float heel = 1.0 - smoothstep(.10,.37,u);
		float shoulder = smoothstep(.16,.38,u)*(1.0-smoothstep(.62,.87,u));
		float clock = beat == 2 ? .26 + flight_seconds : (beat == 0 ? .26*phase : .26 + .23*phase);
		// Approximate thickness along the bent ray. The near and far red
		// inclusions shift relative to one another as the eye circles the lip.
		vec3 ray = refract(-VIEW, n, .64);
		vec3 diagonal = across_view + .63*cross(across_view, along_view);
		vec2 slope = vec2(dot(ray, along_view), dot(ray, diagonal));
		float path = (.032 + .21*shoulder + .09*heel) / max(.72, -dot(ray,n));
		vec2 surface = vec2(stock.y, stock.x + .63*stock.z);
		vec2 deep_layer = surface + slope*path;
		vec2 near_layer = surface + slope*(.27*path);
		float vein = sin(13.0*deep_layer.x + 16.0*deep_layer.y - 8.0*clock);
		float fold = sin(18.0*near_layer.y - 6.0*near_layer.x + 3.9*clock);
		float focus = smoothstep(.32, .90, .61*vein + .39*fold);
		// A soft, slower fold in the viscous pontil; no hot axial core.
		float clot = .5 + .5*sin(7.0*deep_layer.x + 9.0*deep_layer.y - 1.6*clock);
		float ridge = 1.0-smoothstep(.025,.14,min(abs(UV.y-.25),abs(UV.y-.71)));
		float seam = shoulder * (.36 + .64*focus) * ridge;
		float heat = shoulder*(.19 + .69*focus) + .10*rim;
		// The longer path back out from the deep layer absorbs more orange.
		heat *= exp2(-2.1*path);
		pigment = mix(wine.rgb, ruby.rgb, mix(.57 + .36*shoulder, .10 + .16*clot, heel));
		pigment = mix(pigment, carnelian.rgb, heat);
		pigment = mix(pigment, apricot.rgb, seam*(.46 + .42*rim));
		light_in_glass = pigment*(.11 + .16*shoulder) + carnelian.rgb*(.31*heat)
			+ apricot.rgb*seam*(.29 + .17*rim);
		rough = .19 + .10*heel + .045*clot;
	} else {
		// The paid slivers flash fresh faces. Terminal fracture retains a
		// dark-backed chunk amid cooling, broader conchoidal chips.
		float fresh = smoothstep(.32,.90,finish);
		float hot = fresh*(1.0-smoothstep(.06,.72,phase));
		pigment = mix(wine.rgb, ruby.rgb, .28 + .60*fresh);
		pigment = mix(pigment, apricot.rgb, hot*(beat == 3 ? .84 : .55));
		light_in_glass = pigment*.14 + carnelian.rgb*hot*(.31 + .35*rim);
		rough = .21 + .13*(1.0-fresh);
	}
	ALBEDO = pigment;
	ROUGHNESS = rough;
	SPECULAR = .66;
	METALLIC = 0.0;
	EMISSION = light_in_glass;
}

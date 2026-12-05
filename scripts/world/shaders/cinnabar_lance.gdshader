shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Opaque ruby glass. Sample two depths of a folded internal stria through
// a bent ray, not the scene colour. No transparent shell or reflection pass.
uniform int beat = 2; // gather, pontil release, flight, continuing nick, stop, burst
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 wine : source_color = vec4(.21, .038, .086, 1.0);
uniform vec4 ruby : source_color = vec4(.77, .068, .16, 1.0);
uniform vec4 carnelian : source_color = vec4(.96, .225, .124, 1.0);
uniform vec4 apricot : source_color = vec4(1.0, .59, .31, 1.0);

varying vec3 stock;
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
	bool thread = UV2.y > .5;
	piece = UV2.x;
	if (beat == 0 || beat == 2) {
		// For flight the leading station is always on the solved trajectory;
		// the only displacement is BEHIND it, on the two drawn threads.
		float pour = beat == 0 ? smoothstep(.0, .94, phase) : 1.0;
		float breadth = beat == 0 ? mix(.25, .82, pour) : 1.0;
		float pull = beat == 0 ? mix(.16, .56, pour) : 1.0;
		float nose = beat == 0 ? mix(.11, .48, pour) : 0.0;
		float twist = beat == 0 ? -.82 + .86*pour : .04;
		if (thread) {
			float wave = beat == 2 ? TIME*8.0 : phase*3.4;
			twist += UV.x*UV.x*(.35 + .45*sin(wave - 4.0*UV.x + piece));
		}
		NORMAL.xz = turn(NORMAL.xz, twist) / breadth;
		NORMAL.y /= pull;
		NORMAL = normalize(NORMAL);
		VERTEX.xz = breadth*turn(stock.xz, twist);
		VERTEX.y = nose + (stock.y - .275)*pull;
		// Axes in the same space as the fragment view vector, including roll.
		vec2 cheek = turn(vec2(1.0, 0.0), twist);
		across_view = normalize(mat3(MODELVIEW_MATRIX)*vec3(cheek.x, 0.0, cheek.y));
		along_view = normalize(MODELVIEW_MATRIX[1].xyz);
	} else if (beat == 1) {
		// The roots barely move while the two fine ends whip apart, stretch
		// down the cast line and recoil. No detached heel spinning in place.
		float snap = sin(PI*phase);
		float left = 1.0 - smoothstep(.28, 1.0, phase);
		float twist = (.24 + .88*UV.x)*snap;
		VERTEX.xz = turn(stock.xz, twist)*(.77 + .57*snap)*left;
		VERTEX.y = stock.y*(.58 + .72*snap)*left;
		NORMAL.xz = turn(NORMAL.xz, twist);
	} else {
		// These cuts stay rooted to the receipt, not the caster or a guessed
		// floor. Roll each fresh face into view root-first; the small nick is
		// already cold while the terminal fan is still opening.
		float u = UV.x;
		float p = beat == 3 ? min(1.0, phase*1.85) : phase;
		float delay = .018*piece + .11*u;
		float open = smoothstep(delay, delay + .31, p);
		float left = 1.0 - smoothstep(.64, 1.0, p);
		float sweep = (1.0 - open)*u*.76;
		float span = (.09 + .91*open)*left;
		float peel = (.40 + .60*sin(open*1.94))*left;
		VERTEX.xz = turn(stock.xz, sweep)*span;
		VERTEX.y = .003 + stock.y*peel;
		NORMAL.xz = turn(NORMAL.xz, sweep)/max(span, .001);
		NORMAL.y /= max(peel, .001);
		NORMAL = normalize(NORMAL);
	}
}

void fragment() {
	vec3 n = normalize(NORMAL);
	float facing = clamp(dot(n, VIEW), 0.0, 1.0);
	float rim = (1.0-facing)*(1.0-facing);
	vec3 pigment;
	vec3 light_in_glass;
	float rough;
	if ((beat == 0 || beat == 2) && UV2.y < .5) {
		float u = clamp((stock.y + 1.25)/1.525, 0.0, 1.0);
		float heel = 1.0 - smoothstep(.10,.37,u);
		float shoulder = smoothstep(.16,.38,u)*(1.0-smoothstep(.62,.87,u));
		float clock = beat == 2 ? TIME : .26*phase;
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
		// A single hot incision continues the raised lip all the way to the
		// point. The broader face stays ruby, separate from the orange wake.
		float nib = smoothstep(.62, .95, u)*(.36 + .64*ridge);
		pigment = mix(pigment, carnelian.rgb, .64*nib);
		light_in_glass += apricot.rgb*(.55*nib);
		rough = .19 + .10*heel + .045*clot;
	} else if (beat <= 2) {
		// Heat drawn into long fibres, darkening to wine at their fine ends.
		float flow = beat == 2 ? TIME*7.0 : phase*4.8;
		float gleam = .5 + .5*cos(7.0*UV.x - flow + 1.9*piece);
		float heat = (1.0 - smoothstep(.30, 1.0, UV.x))*(.54 + .35*gleam);
		pigment = mix(ruby.rgb, carnelian.rgb, .18 + .70*heat);
		light_in_glass = carnelian.rgb*(.27 + .52*heat) + apricot.rgb*(.22*gleam*rim);
		rough = .22;
	} else {
		float p = beat == 3 ? min(1.0, phase*1.85) : phase;
		float fresh = 1.0 - smoothstep(.035, .31, abs(UV.y - .25));
		float front = 1.0 - smoothstep(.0, .40, abs(2.5*p - UV.x - .045*piece));
		float hot = (1.0 - smoothstep(.18, .83, p))*(.37 + .63*front);
		pigment = mix(wine.rgb, ruby.rgb, .40 + .52*fresh);
		pigment = mix(pigment, apricot.rgb, hot*(.19 + .66*fresh));
		light_in_glass = pigment*.17 + carnelian.rgb*hot*(.44 + .42*rim);
		rough = .21 + .11*(1.0 - fresh);
	}
	ALBEDO = pigment;
	ROUGHNESS = rough;
	SPECULAR = .66;
	METALLIC = 0.0;
	EMISSION = light_in_glass;
}

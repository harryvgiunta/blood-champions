shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Opaque ruby glass: a dark back cut and one bright fold under the lip.
// The fold shifts across the face with the eye; no scene read or extra pass.
uniform int beat = 2; // gather, pontil release, flight, continuing nick, stop, burst
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 wine : source_color = vec4(.21, .038, .086, 1.0);
uniform vec4 ruby : source_color = vec4(.77, .068, .16, 1.0);
uniform vec4 carnelian : source_color = vec4(.96, .225, .124, 1.0);
uniform vec4 apricot : source_color = vec4(1.0, .59, .31, 1.0);

varying float station;
varying float piece;
varying float rear_facet;

vec2 turn(vec2 v, float a) {
	float s = sin(a);
	float c = cos(a);
	return vec2(c*v.x - s*v.y, s*v.x + c*v.y);
}

void vertex() {
	vec3 stock = VERTEX;
	bool thread = UV2.y > .5;
	piece = UV2.x;
	// The shoulder-facing bevel of the drawn glass, not the whole blade.
	rear_facet = clamp(-NORMAL.y * 4.5, 0.0, 1.0);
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
		station = clamp((stock.y + 1.12) / 1.395, 0.0, 1.0);
	} else if (beat == 1) {
		// The roots barely move while the two fine ends whip apart, stretch
		// down the cast line and recoil. No detached heel spinning in place.
		float snap = sin(PI*phase);
		float left = 1.0 - smoothstep(.28, 1.0, phase);
		float twist = (.24 + .88*UV.x)*snap;
		VERTEX.xz = turn(stock.xz, twist)*(.77 + .57*snap)*left;
		VERTEX.y = stock.y*(.58 + .72*snap)*left;
		NORMAL.xz = turn(NORMAL.xz, twist);
	} else if (beat == 3) {
		// Show the full nick on the receipt frame; pinch it shut while the
		// bolt continues. A pass never grows into the fan of a stopped shot.
		VERTEX *= 1.0 - smoothstep(.12, .53, phase);
		VERTEX.y += .003;
	} else {
		// Terminal cuts peel open root-first on the struck plane.
		float u = UV.x;
		float p = phase;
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
		// One wide wine cheek, one ruby cheek. The lip is broad enough to
		// catch on the rear shoulder as well as the taper; no tiny veins.
		float cheek = smoothstep(.05, .23, UV.y) * (1.0 - smoothstep(.36, .66, UV.y));
		float bevel = 1.0 - smoothstep(.035, .15, abs(UV.y - .25));
		float point = smoothstep(.53, .96, station);
		float undercut = abs(UV.y - (.35 + .16 * facing - .13 * station));
		float fold = 1.0 - smoothstep(.03, .17, undercut);
		float lip = max(bevel * (.44 + .32 * rim + .24 * point), rear_facet * (.45 + .55 * cheek));
		pigment = mix(wine.rgb, ruby.rgb, .23 + .58 * cheek + .16 * fold);
		pigment = mix(pigment, carnelian.rgb, .32 * fold + .47 * point);
		pigment = mix(pigment, apricot.rgb, lip);
		light_in_glass = pigment * (.14 + .16 * cheek) + apricot.rgb * (.68 * lip + .26 * point);
		rough = .28 - .12 * cheek;
	} else if (beat <= 2) {
		// Heat drawn into long fibres, darkening to wine at their fine ends.
		float heat = (1.0 - smoothstep(.10, .91, UV.x)) * (1.0 - .52 * piece);
		pigment = mix(wine.rgb, carnelian.rgb, .19 + .54 * heat);
		light_in_glass = pigment * (.10 + .28 * heat) + ruby.rgb * .09 * rim;
		rough = .26;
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

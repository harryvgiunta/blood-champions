shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec2 angles;
uniform vec3 wrist;
uniform float reach = 1.7;
uniform float edge_y = 1.1;
varying vec3 stock;
varying float face;
varying float seed_value;
varying float bank;
varying float bridge;

void vertex() {
	stock = VERTEX;
	face = floor(COLOR.r * 5.0 + .5);
	bank = COLOR.g;
	seed_value = COLOR.b;
	bridge = UV2.x;
	float pry = smoothstep(.09, .52, phase);
	float spring = smoothstep(.55, .67, phase) * (1.0 - smoothstep(.68, .93, phase));
	float split = bank * (pry * .065 + spring * .03);
	float theta = mix(angles.x, angles.y, stock.x);
	vec2 radial = vec2(sin(theta), -cos(theta));
	float r = max(.04, stock.z - split) * reach;
	// Even at full cleave the heel begins on the received wrist side. The
	// bevel crosses downwards, with a short, harder kick under its beard.
	float sweep = smoothstep(0.0, .58, stock.x);
	vec2 heel = mix(wrist.xz, radial * r, .52);
	vec2 xz = mix(heel, radial * r, sweep);
	float lift = stock.y - .28 * stock.x + .09 * sin(stock.x * 3.45);
	lift += bank * (.08 * pry - .11 * spring) - .060 * smoothstep(.84, 1.0, stock.x);
	VERTEX = vec3(xz.x, mix(wrist.y, edge_y, .63 + .37 * sweep) + lift, xz.y) - wrist;
}

float bark_field(vec2 p) {
	float lo = sin(p.y * 17.0 + p.x * 2.0 + 2.2 * sin(p.x * 4.7));
	return .50 + .30 * lo + .20 * sin(p.y * 46.0 + p.x * 7.3 + lo * 1.5);
}

void fragment() {
	float front = 1.08 * smoothstep(-.06, .34, phase);
	float display = 1.0 - smoothstep(front - .026, front + .008, stock.x);
	// Resin tacks stretch between moving banks, neck, then snap in the
	// middle. Recession runs back to each root instead of bursting outward.
	if (face > 4.5) {
		float gap = .55 * smoothstep(.48 + .13 * seed_value, .72 + .12 * seed_value, phase);
		if (abs(bridge - .5) < gap) { discard; }
	}
	float retract = smoothstep(.54, 1.0, phase);
	display *= smoothstep(retract * 1.09 - .07, retract * 1.09 + .015, stock.x);
	if (display < .02) { discard; }
	// Cranked bevels keep their own facets after the polar warp.
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	n *= dot(n, VIEW) < 0.0 ? -1.0 : 1.0;
	NORMAL = n;
	float grazing = pow(1.0 - abs(dot(n, VIEW)), 2.0);
	vec2 p = vec2(stock.x, stock.z + stock.y * 1.2);
	float grain = bark_field(p);
	vec3 dark = mix(vec3(.039,.012,.007), vec3(.24,.086,.021), grain);
	vec3 bast = mix(vec3(.22,.068,.015), vec3(.57,.31,.097), grain);
	float flow = sin(p.y * 37.0 + 4.0 * sin(p.x * 5.0) + 2.7 * p.x);
	float occlusion = .4 + .6 * smoothstep(-1.0, .85, flow + stock.y * 2.2);
	vec3 sap = mix(vec3(.39,.074,.006), vec3(1.0,.49,.035), occlusion);
	vec3 pollen = vec3(1.0,.72,.23);
	vec3 pigment = face < .5 ? dark : (face < 1.5 ? bast : sap);
	float glow = .03;
	float rough = .83;
	float density = 1.0;
	if (face > 1.5) {
		pigment = mix(pigment, pollen, grazing * .69);
		glow = .14 + .21 * occlusion + .19 * grazing;
		rough = .22 + .09 * grain;
		density = .70 + .22 * grazing;
	}
	if (face > 2.5) {
		pigment = mix(sap, pollen, face > 3.5 ? .92 : .46);
		density = .94;
		glow = face > 3.5 ? .51 : .31;
	}
	ALBEDO = pigment * (.92 + .08 * seed_value);
	EMISSION = pigment * glow;
	ROUGHNESS = rough;
	SPECULAR = face < 1.5 ? .26 : .62;
	ALPHA = display * density;
}

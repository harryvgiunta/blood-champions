shader_type spatial;
render_mode cull_disabled, blend_mix, diffuse_burley, specular_schlick_ggx;

uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec3 needle;
uniform float reach;
uniform float sector;
uniform float entry_side;
uniform bool reverse_face;
uniform vec4 rose : source_color = vec4(0.86,0.32,0.42,1.0);
uniform vec4 mulberry : source_color = vec4(0.32,0.063,0.16,1.0);
uniform vec4 ivory : source_color = vec4(1.0,0.89,0.76,1.0);

varying float warp;
varying float weft;

vec3 spool(float t, float fork, float slack) {
	float angle = sector * entry_side * mix(0.83,-0.89,t);
	vec3 radial = vec3(sin(angle),0.0,-cos(angle));
	float gather = smoothstep(0.0,0.56,t);
	float distance_m = mix(min(length(needle.xz),0.60*reach),reach*0.93,gather);
	// The split opens an eye at midspan and crosses back through it before
	// the two free ends. Reducing the slack actually closes that eye.
	float eye = sin(PI * clamp((t-0.12)/0.66,0.0,1.0));
	float end = smoothstep(0.78,1.0,t);
	float drape = slack * (0.24*sin(TAU*t) + fork*(-0.46*eye + 0.25*end));
	float bank = fork * slack * (0.12*eye - 0.09*end);
	float slope = reverse_face ? 0.30 : -0.20;
	vec3 sweep = radial*(distance_m + bank) + vec3(0.0,needle.y + drape + slope*t,0.0);
	return mix(needle,sweep,smoothstep(-0.01,0.30,t));
}

void vertex() {
	float t = VERTEX.x;
	float fork = UV2.x;
	float slack = reverse_face ? 0.62*(1.0-smoothstep(0.06,0.63,phase)) : 1.0-0.39*smoothstep(0.45,0.92,phase);
	vec3 p = spool(t,fork,slack);
	vec3 delta = spool(t+0.002,fork,slack) - spool(t-0.002,fork,slack);
	vec3 along = dot(delta,delta) > 1e-12 ? normalize(delta) : vec3(-entry_side,0,0);
	vec3 radial = normalize(cross(vec3(0,1,0),along) + vec3(0,0,0.00001));
	vec3 upright = normalize(cross(along,radial));
	float turn = (reverse_face ? -0.82 : 0.25) + sin(5.7*t + 1.8*phase + fork)*slack + 0.42*t;
	vec3 width_axis = upright*cos(turn) + radial*sin(turn);
	vec3 face = cross(along,width_axis);
	VERTEX = p + width_axis*VERTEX.y + face*VERTEX.z;
	NORMAL = normalize(along*NORMAL.x + width_axis*NORMAL.y + face*NORMAL.z);
	warp = t;
	// Parameter runs round both faces of the closed hemmed cloth.
	float section = UV.y * 6.0;
	weft = clamp(min(section,5.0-section)*0.5,0.0,1.0);
}

void fragment() {
	float fork = UV2.x;
	float front = mix(0.12,1.08,smoothstep(0.0,reverse_face ? 0.49 : 0.39,phase));
	float tail = 0.99*smoothstep(reverse_face ? 0.62 : 0.53,1.0,phase);
	float cover = (1.0-smoothstep(front-0.055,front,warp)) * smoothstep(tail-0.09,tail+0.01,warp);
	if (cover < 0.012) { discard; }
	float rib_phase = 58.0*warp + 1.6*weft;
	float rib = sin(TAU*rib_phase) * (1.0-smoothstep(0.22,0.50,fwidth(rib_phase)));
	vec3 dye = reverse_face ? mulberry.rgb : mix(rose.rgb,ivory.rgb,fork*0.83);
	float flare = pow(0.5+0.5*cos(13.0*warp - 2.9*weft - 5.0*phase),5.0);
	dye = mix(dye,rose.rgb + ivory.rgb*0.20,0.21*flare);
	// Continuous ivory piping on the heavy fold; the loose side is sewn
	// with spaced, diagonal running stitches just inboard of its hem.
	float selvedge = smoothstep(reverse_face ? 0.77 : 0.89,0.97,weft);
	float stitch_wave = 0.5+0.5*cos(TAU*(warp*18.0 - weft*0.80));
	float stitch = (1.0-smoothstep(0.035,0.11,abs(weft-0.23))) * smoothstep(0.33,0.67,stitch_wave);
	float binding = max(selvedge,stitch*(reverse_face ? 0.16 : 1.0));
	vec3 yarn = mix(ivory.rgb,rose.rgb,0.62*fork);
	ALBEDO = mix(dye*(0.97+0.03*rib),yarn,binding);
	ROUGHNESS = mix(0.46-0.11*flare,0.33,binding);
	SPECULAR = 0.56;
	EMISSION = dye*0.12 + yarn*binding*(reverse_face ? 0.71 : 0.31);
	ALPHA = cover * (1.0-smoothstep(0.84,1.0,phase));
}

shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;

uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform bool returning = false;
uniform vec4 velvet : source_color = vec4(.044,.26,.13,1.0);
uniform vec4 plum : source_color = vec4(.26,.78,.31,1.0);
uniform vec4 lilac : source_color = vec4(.79,.98,.29,1.0);
uniform vec4 nacre : source_color = vec4(.92,1.0,.73,1.0);
uniform vec4 kohl : source_color = vec4(.026,.085,.046,1.0);
varying vec2 chart;
varying float aperture;
varying float is_silk;

void vertex() {
	chart = UV2 + UV * vec2(.0625, .25); // 16 gores x 4 spans
	is_silk = 1.0 - COLOR.r;
	float along = clamp(-VERTEX.z, 0.0, 1.0);
	float peel = smoothstep(0.0,.42, phase - .10 * (1.0 - along));
	float shut = smoothstep(.03,.77, phase - .10 * along);
	aperture = returning ? .86 * (1.0 - shut) : .20 + .80 * peel;
	// Unpleat from the steel, one rib after the next. Don't swing the root
	// around the hand. On the backstroke the hem puckers into a crooked seam.
	float spread = .065 + .935 * aperture;
	float bias = sin(along * 14.0) * (1.0 - aperture);
	vec2 fold = VERTEX.xy * vec2(spread, .13 + .87 * aperture);
	float angle = -.49 * (1.0 - aperture) + .20 * sin(5.0 * along) * aperture;
	VERTEX.xy = vec2(cos(angle)*fold.x - sin(angle)*fold.y,
		sin(angle)*fold.x + cos(angle)*fold.y);
	VERTEX.y += .023 * bias;
	VERTEX.z += returning ? .064 * shut : -.035 * peel;
}

// A pointed cell rather than a circle: the ribs tighten around its ends.
float pane(vec2 p, vec2 center, vec2 radius, float slant) {
	vec2 q = p - center;
	q.x += slant * q.y;
	q /= radius;
	return abs(q.y) + q.x*q.x;
}

void fragment() {
	float open = smoothstep(.04,.91,aperture);
	vec2 p = chart;
	float cell_width = mix(.065,1.0,open);
	float cell = pane(p,vec2(.233,.64),vec2(.105*cell_width,.27),-.13);
	cell = min(cell,pane(p,vec2(.446,.60),vec2(.070*cell_width,.22),.045));
	cell = min(cell,pane(p,vec2(.776,.57),vec2(.058*cell_width,.21),.09));
	float glass = (1.0 - smoothstep(.84,1.05,cell)) * open;
	float vein = abs(sin(3.14159 * (7.0*p.x + .25*p.y*p.y)));
	float hem = smoothstep(.84,.94,p.y);
	vec3 pigment = mix(velvet.rgb,plum.rgb, .29 + .64 * p.y);
	pigment = mix(pigment,velvet.rgb, .65*(1.0-smoothstep(.04,.18,vein)));
	pigment = mix(pigment,lilac.rgb,hem*(1.0-smoothstep(.945,.998,p.y)));
	pigment = mix(pigment,nacre.rgb,glass);
	vec2 eye = (p - vec2(.622,.70)) / vec2(.081,.16);
	eye.x += .20 * eye.y;
	float spot = length(eye);
	pigment = mix(pigment,lilac.rgb,(1.0-smoothstep(.88,1.03,spot))*open);
	pigment = mix(pigment,kohl.rgb,(1.0-smoothstep(.62,.81,spot))*open);
	// As the windows close the binding remains: discrete light stitches
	// cross the last strip of dark nap. Silk outlasts the velvet by a beat.
	float stitch = smoothstep(.32,.62,fract(p.x*6.0 + .38*p.y));
	pigment = mix(pigment,mix(plum.rgb,nacre.rgb,stitch), (1.0-open)*.89);
	pigment = mix(pigment,nacre.rgb, is_silk);
	float torn = returning ? (1.0-open)*(1.0-stitch)*smoothstep(.36,.64,phase) : 0.0;
	float opacity = mix(.97 - .26*glass, .96, is_silk);
	ALBEDO = pigment;
	ALPHA = opacity * (1.0 - .93*torn*(1.0-is_silk)) *
		(1.0 - smoothstep(.77 + .08*is_silk,1.0,phase));
}

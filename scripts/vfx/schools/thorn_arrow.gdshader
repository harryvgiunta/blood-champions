shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform int kind = 0;
uniform bool on_shaft = true;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
varying vec3 stock;
varying float finish;

vec2 roll(vec2 p, float a) {
	return cos(a)*p + sin(a)*vec2(-p.y, p.x);
}

vec3 hinge(vec3 p, vec3 axis, float a) {
	return p*cos(a) + cross(axis,p)*sin(a) + axis*dot(axis,p)*(1.0-cos(a));
}

void vertex() {
	stock = VERTEX;
	finish = UV2.y;
	if (on_shaft) {
		// The leading end locks first. Torsion and radial compression travel
		// down the same continuous section, then overshoot and settle once.
		float root = kind == 0 ? 0.59 : 0.0;
		float len = kind == 0 ? 0.36 : (kind == 1 ? 0.43 : 0.49);
		float t = clamp((stock.z-root)/len,0.0,1.0);
		float load = (1.0-phase)*(1.0-phase)*cos(phase*8.0);
		float flex = kind == 0 ? 1.05 : (kind == 1 ? 0.60 : 0.78);
		float weight = t*t*(3.0-2.0*t);
		float slope = 6.0*t*(1.0-t)/len;
		float angle = -load*flex*weight;
		float radius = 1.0 - 0.22*weight*load;
		vec2 xy = roll(stock.xy,angle);
		vec2 grad = (-0.22*xy - radius*flex*vec2(-xy.y,xy.x))*load*slope;
		VERTEX.xy = xy*radius;
		NORMAL.xy = roll(NORMAL.xy,angle)/radius;
		NORMAL = normalize(vec3(NORMAL.xy,NORMAL.z-dot(grad,NORMAL.xy)));
		if (finish > 3.5) {
			vec3 r = vec3(cos(UV2.x),sin(UV2.x),0.0);
			vec3 axis = vec3(-r.y,r.x,0.0);
			float slip = smoothstep(0.18,1.0,phase);
			vec3 pivot = vec3(r.xy*0.19,0.314);
			float scale = 1.0-smoothstep(0.64,1.0,phase);
			VERTEX = pivot + hinge(VERTEX-pivot,axis,slip*1.8)*scale + (r*0.16 + vec3(0.0,0.0,0.32))*slip;
			NORMAL = hinge(NORMAL,axis,slip*1.8);
		}
	} else {
		// The lighter cambium remains on the same piece of bark as it turns
		// over. Translate in the shot frame, let gravity pull in world space.
		vec3 rad = vec3(cos(UV2.x),sin(UV2.x),0.0);
		vec3 axis = vec3(-rad.y,rad.x,0.0);
		float p = smoothstep(0.03,0.91,phase);
		float turn = (1.30 + 0.26*rad.x)*p - 0.17*sin(phase*9.0)*(1.0-phase);
		vec3 center = rad*0.16;
		float size = (0.72 + 0.28*smoothstep(0.0,0.22,phase)) * (1.0-smoothstep(0.56,1.0,phase));
		VERTEX = center + hinge(stock-center,axis,turn)*size + rad*(0.32*p) + vec3(0.0,0.0,0.12*p);
		VERTEX += transpose(mat3(MODEL_MATRIX))*vec3(0.0,-0.38*phase*phase,0.0);
		NORMAL = hinge(NORMAL,axis,turn);
	}
}

void fragment() {
	float steel = step(2.5,finish)*(1.0-step(3.5,finish));
	float bark = step(1.5,finish)*(1.0-steel);
	// Restrained longitudinal fibres: the bevels and raised lips, not this
	// texture, supply the large-scale light and shade. Filter at range.
	float coord = dot(stock.xy,vec2(94.0, 61.0)) + 1.8*sin(18.0*stock.z + stock.x*12.0);
	float grain = sin(coord)*(1.0-smoothstep(0.3,2.9,fwidth(coord)));
	float torn = sin(stock.z*25.0 + grain)*grain;
	ALBEDO = COLOR.rgb * (1.0 + mix(0.062,0.022,steel)*grain + bark*0.055*torn);
	ROUGHNESS = mix(0.72+bark*0.12,0.38,steel) + 0.035*grain;
	METALLIC = 0.60*steel;
	SPECULAR = mix(0.25,0.49,steel);
}

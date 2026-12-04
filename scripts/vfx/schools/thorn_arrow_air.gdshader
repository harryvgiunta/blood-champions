shader_type spatial;
render_mode cull_back, blend_mix, diffuse_burley, specular_schlick_ggx;

// A soft pass at the vacated nock only. The moving arrow itself is opaque.
uniform int kind = 0;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
varying vec3 stock;
varying float stream;

vec2 roll(vec2 p, float a) {
	return cos(a)*p + sin(a)*vec2(-p.y,p.x);
}

void vertex() {
	stock = VERTEX;
	stream = UV.x;
	float spring = smoothstep(0.035,0.43,phase);
	float late = smoothstep(0.33,1.0,phase);
	float recoil = sin(phase*11.0)*0.09*(1.0-phase);
	float radial = 0.48 + 0.66*spring + late*0.20 + recoil;
	float axial = kind == 0 ? 0.62 + 0.61*spring : 0.55 + 0.92*spring - 0.20*late;
	float curl = kind == 0 ? (0.65*spring - 0.20*late) : (0.21*spring + 0.22*late);
	float a = curl*(0.2 + 0.8*stream) - 0.31*(1.0-spring);
	VERTEX.xy = roll(stock.xy,a)*radial;
	VERTEX.z = stock.z*axial + 0.09*spring;
	NORMAL = normalize(vec3(roll(NORMAL.xy,a)/radial,NORMAL.z/axial));
	if (kind == 0) {
		VERTEX += transpose(mat3(MODEL_MATRIX))*vec3(0.0,0.095*late,0.0);
	}
}

void fragment() {
	float fold = sin(stock.x*19.0 + stream*4.8 - phase*2.8) + 0.6*sin(stock.y*23.0-stock.z*13.0+phase*3.7);
	float density = 0.75 + 0.12*fold;
	float facing = max(dot(normalize(NORMAL),normalize(VIEW)),0.0);
	float edge = smoothstep(0.015,0.72,facing);
	float dissipation = smoothstep(0.38,1.0,phase);
	float remaining = 1.0-smoothstep(0.0,1.0,dissipation*(1.42-0.24*density));
	ALBEDO = COLOR.rgb * (0.90 + 0.05*fold);
	ROUGHNESS = kind == 0 ? 0.93 : 0.65;
	SPECULAR = 0.15;
	ALPHA = (kind == 0 ? 0.55 : 0.62)*density*edge*remaining;
}

shader_type spatial;
render_mode cull_back, blend_mix, depth_prepass_alpha, diffuse_burley, specular_schlick_ggx;

uniform float phase : hint_range(0.0, 1.0) = 0.0;
// World-space receipt, expressed in the grip frame. The controls are inside
// the actual arc. A short pocket travels the curve; no full swept polygon.
uniform vec3 start = vec3(0.6,0.3,-0.5);
uniform vec3 bend_a = vec3(0.4,0.1,-1.0);
uniform vec3 bend_b = vec3(-0.4,-0.2,-1.0);
uniform vec3 finish = vec3(-0.6,-0.3,-0.5);
uniform float trail = 0.55;
uniform float weight = 0.4;
uniform vec4 silt : source_color = vec4(0.21,0.23,0.24,1.0);
uniform vec4 silver : source_color = vec4(0.84,0.85,0.83,1.0);
uniform vec4 air : source_color = vec4(0.56,0.61,0.63,1.0);

varying vec3 grain_pos;
varying float density;

vec3 unit_or(vec3 v, vec3 fallback) {
	float d = dot(v,v);
	return d > 1e-9 ? v * inversesqrt(max(d,1e-9)) : fallback;
}

void vertex() {
	float lag = UV2.x;
	bool mist = UV2.y > 0.5;
	float p = max(0.0, phase - lag * smoothstep(0.0,0.32,phase));
	float drive = smoothstep(0.0,0.38 + 0.10 * weight,p);
	float exhale = smoothstep(0.38,1.0,p);
	// The stroke has landed. The lip settles the last fraction onto the
	// receipt; the long tail overtakes it, never running past the steel.
	float head = 0.84 + 0.16 * drive;
	float extension = trail * (1.38 - 0.93 * exhale);
	float t = clamp(head - (1.0 - VERTEX.x) * extension,0.0,1.0);
	vec3 ab = mix(start,bend_a,t);
	vec3 bc = mix(bend_a,bend_b,t);
	vec3 cd = mix(bend_b,finish,t);
	vec3 a = mix(ab,bc,t);
	vec3 b = mix(bc,cd,t);
	vec3 centre = mix(a,b,t);
	vec3 velocity = 3.0 * (b-a);
	vec3 chord = unit_or(finish-start,vec3(1,0,0));
	vec3 tangent = unit_or(velocity,chord);
	vec3 plane = unit_or(cross(vec3(0,0,-1),chord),vec3(0,1,0));
	vec3 backup = abs(tangent.y) < 0.85 ? vec3(0,1,0) : vec3(1,0,0);
	vec3 side = unit_or(cross(tangent,plane),normalize(cross(tangent,backup)));
	vec3 up = cross(side,tangent);
	float pump = 0.82 + 0.32 * sin(3.14159 * drive);
	float scale = pump * (mist ? (1.0 + 0.24 * exhale) : (1.0 - 0.73 * exhale));
	vec2 section = VERTEX.yz * scale;
	vec3 offset = up * section.x + side * section.y;
	grain_pos = vec3(VERTEX.x * 2.8,VERTEX.yz * 10.0);
	VERTEX = centre + offset;
	VERTEX.y -= exhale * exhale * (mist ? 0.06 : 0.12);
	// Transport the section normal, accounting for compression along the guide.
	float run = max(0.006, length(velocity) * extension);
	NORMAL = unit_or(tangent * (NORMAL.x * scale) + run * (NORMAL.y * up + NORMAL.z * side), up);
	density = 1.0 - smoothstep(mist ? 0.44 : 0.35,1.0,phase);
}

float hash3(vec3 at) {
	vec3 h = fract(at * vec3(0.1137,0.1031,0.0973));
	h += dot(h,h.yxz + 19.19);
	return fract((h.x + h.y) * h.z);
}

float grit(vec3 at) {
	vec3 cell = floor(at);
	vec3 f = fract(at);
	f = f * f * (3.0 - 2.0 * f);
	vec4 lo = vec4(hash3(cell),hash3(cell+vec3(1,0,0)),hash3(cell+vec3(0,1,0)),hash3(cell+vec3(1,1,0)));
	cell.z += 1.0;
	vec4 hi = vec4(hash3(cell),hash3(cell+vec3(1,0,0)),hash3(cell+vec3(0,1,0)),hash3(cell+vec3(1,1,0)));
	vec4 xy = mix(lo,hi,f.z);
	vec2 y = mix(xy.xz,xy.yw,f.x);
	return mix(y.x,y.y,f.y);
}

void fragment() {
	bool lip = UV2.y < 0.5;
	float grain = grit(grain_pos * vec3(1.3,2.1,2.1) - vec3(phase * 0.32,0.0,0.0));
	float grazing = 1.0 - abs(dot(normalize(NORMAL),VIEW));
	// A short oblique pressure seam across the blunt front. No long specular
	// along the stroke: the rolled, porous material behind it is mostly air.
	float seam = 0.72 + 0.13 * cos(6.28318 * UV.y + 0.55);
	float nick = lip ? 1.0 - smoothstep(0.07,0.26,abs(UV.x-seam)) : 0.0;
	vec3 pigment = mix(silt.rgb,air.rgb,lip ? 0.23 + 0.21 * grain : 0.48 + 0.32 * grain);
	ALBEDO = mix(pigment,silver.rgb,nick * (0.70 + 0.24 * grazing));
	ROUGHNESS = mix(0.91,0.48,nick);
	SPECULAR = mix(0.15,0.37,nick);
	float cover = lip ? 0.93 : (0.10 + 0.27 * grain + 0.16 * grazing) * smoothstep(0.0,0.67,UV.x);
	ALPHA = cover * density;
}

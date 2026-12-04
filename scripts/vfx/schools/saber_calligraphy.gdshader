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
uniform vec4 silt : source_color = vec4(0.37,0.36,0.34,1.0);
uniform vec4 chaff : source_color = vec4(0.78,0.70,0.59,1.0);
uniform vec4 air : source_color = vec4(0.71,0.76,0.74,1.0);

varying vec3 grain_pos;
varying float density;
varying float front_heat;

void vertex() {
	float lag = UV2.x;
	bool mist = abs(UV2.y - 1.0) < 0.1;
	float p = max(0.0, phase - lag * smoothstep(0.0,0.32,phase));
	float drive = smoothstep(0.03,0.55 + 0.13 * weight,p);
	float exhale = smoothstep(0.55,1.0,p);
	float fold = smoothstep(0.15,0.52,p) * (1.0 - smoothstep(0.67,1.0,p));
	float head = 0.25 + 0.72 * drive;
	// The arrested lip yields once; only the tail continues to close on it.
	head += 0.018 * sin(3.14159 * exhale) * (1.0 - exhale);
	float extension = min(trail * (0.41 + 0.59 * fold),head - 0.01);
	float t = head - (1.0 - VERTEX.x) * extension;
	vec3 ab = mix(start,bend_a,t);
	vec3 bc = mix(bend_a,bend_b,t);
	vec3 cd = mix(bend_b,finish,t);
	vec3 a = mix(ab,bc,t);
	vec3 b = mix(bc,cd,t);
	vec3 centre = mix(a,b,t);
	vec3 velocity = 3.0 * (b-a);
	float speed = max(length(velocity),0.0001);
	vec3 tangent = velocity / speed;
	// Frame the section against the cutting plane, not the camera. A low
	// return therefore really shows the underside of the same turned fold.
	vec3 plane = normalize(cross(vec3(0.0,0.0,-1.0),finish-start));
	vec3 side_raw = cross(tangent,plane);
	float side_len = max(length(side_raw),0.001);
	vec3 side = side_raw / side_len;
	vec3 up = cross(side,tangent);
	float pump = 0.48 + 0.69 * smoothstep(0.0,0.19,p) - 0.28 * drive;
	float scale = pump * (mist ? (1.0 + 0.40 * exhale) : (1.0 - 0.84 * exhale));
	vec2 section = VERTEX.yz * scale;
	vec3 offset = up * section.x + side * section.y;
	grain_pos = vec3(VERTEX.x * 2.8,VERTEX.yz * 10.0);
	VERTEX = centre + offset;
	VERTEX.y -= exhale * exhale * (mist ? 0.06 : 0.12);
	// Transform the loft normals with the bent section's Jacobian. The cap
	// and back normals turn with the advancing nose even at steep incidence.
	vec3 accel = 6.0 * (cd - 2.0 * bc + ab);
	vec3 dtan = (accel - tangent * dot(accel,tangent)) / speed;
	vec3 ds = cross(dtan,plane);
	ds = (ds - side * dot(ds,side)) / side_len;
	vec3 dup = cross(ds,tangent) + cross(side,dtan);
	vec3 dx = (velocity + dup * section.x + ds * section.y) * extension;
	NORMAL = normalize(tangent * (NORMAL.x * scale) + NORMAL.y * cross(side,dx) + NORMAL.z * cross(dx,up));
	density = (0.72 + 0.28 * smoothstep(0.0,0.12,phase)) * (1.0 - smoothstep(mist ? 0.64 : 0.56,1.0,phase));
	front_heat = smoothstep(0.09,0.31,p) * (1.0 - smoothstep(0.48,0.75,p));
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
	bool mist = abs(UV2.y - 1.0) < 0.1;
	bool facet = UV2.y > 1.5;
	if (facet) {
		vec3 face = cross(dFdx(VERTEX),dFdy(VERTEX));
		face *= inversesqrt(max(dot(face,face),1e-16));
		NORMAL = normalize(NORMAL + face * (dot(face,NORMAL) < 0.0 ? -2.0 : 2.0));
	}
	float grain = grit(grain_pos * 2.6 - vec3(phase * 0.48,0.0,0.0));
	vec3 dust = mix(silt.rgb,chaff.rgb,0.12 + 0.44 * grain);
	ALBEDO = mist ? mix(dust,air.rgb,0.62) : (facet ? mix(chaff.rgb,air.rgb,0.62 * front_heat) : dust);
	ROUGHNESS = facet ? 0.48 : 0.93;
	SPECULAR = facet ? 0.42 : 0.15;
	// A depth-writing dense fold inside one soft, thinning outer skin. Quiet
	// near/far faces and frayed ends, no strobing alpha cut into the highlights.
	float cover = 1.0;
	if (mist) {
		float grazing = 1.0 - abs(dot(normalize(NORMAL),VIEW));
		cover = (0.12 + 0.44 * smoothstep(0.16,0.84,grain)) * (1.0 - 0.61 * grazing);
		cover *= smoothstep(0.0,0.32,UV.x);
	}
	ALPHA = cover * density;
}

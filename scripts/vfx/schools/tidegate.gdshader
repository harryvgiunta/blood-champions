shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 board_turn = vec4(0.0, 0.0, 0.0, 1.0);
uniform float board_fit = 1.0;
uniform float reach = 2.1;
uniform float half_arc = 1.1345;
uniform vec2 hub = vec2(0.0); // body's strike centre relative to the fitted hinge (XZ)

varying vec3 drawing;
varying float leaf;
varying float along;

vec3 twist(vec3 v, vec4 q) {
	return v + 2.0*cross(q.xyz, cross(q.xyz, v) + q.w*v);
}

vec3 tip_down(vec3 v, float c, float s) {
	return vec3(v.x, c*v.y - s*v.z, s*v.y + c*v.z);
}

void vertex() {
	drawing = VERTEX;
	leaf = UV2.y; // pierced metal, breaker, foam, bearing
	vec3 p = VERTEX;
	vec3 n = NORMAL;
	along = 0.0;
	float unfurl = 0.0;
	if (leaf < 1.5) {
		float r = length(p.xz);
		float a = atan(p.x, -p.z);
		vec2 er = vec2(sin(a), -cos(a));
		vec2 et = vec2(cos(a), sin(a));
		along = leaf < 0.5 ? UV2.x : clamp(0.5 + a/2.1, 0.0, 1.0);
		// Compress the stowed leaves into a short stack laid up the board.
		// As each opens it turns toward its own station on the booked front.
		// At radius 1 the endpoint is measured from the body, NOT the board.
		unfurl = smoothstep(0.0, 0.48, phase - 0.10*along);
		float spread = mix(0.14, half_arc/1.05, unfurl);
		float bearing = a*spread - 0.27*(1.0-unfurl);
		vec2 ray = vec2(sin(bearing), -cos(bearing));
		vec2 tangent = vec2(cos(bearing), sin(bearing));
		float length_scale = mix(0.24*board_fit, reach, unfurl);
		vec2 dr = ray*length_scale + hub*unfurl;
		vec2 dt = tangent*length_scale*spread;
		float flood = smoothstep(0.09, 0.57, phase - 0.13*along);
		float drain = smoothstep(0.70, 1.0, phase - 0.05*along);
		float height = leaf < 0.5 ? mix(0.64, 1.0, unfurl) : (0.18 + 0.82*flood)*(1.0-0.66*drain);
		height *= mix(1.0, board_fit, 0.38);
		p.xz = dr*r;
		p.y *= height;
		// Inverse transpose of the radial/tangential fit (hub shears it).
		float det = dr.x*dt.y - dr.y*dt.x;
		vec2 components = vec2(dot(n.xz, er), dot(n.xz, et));
		n.xz = (vec2(dt.y, -dt.x)*components.x + vec2(-dr.y, dr.x)*components.y) / max(det, 0.001);
		n.y /= height;
		float pitch = 0.99*(1.0 - unfurl);
		p = tip_down(p, cos(pitch), sin(pitch));
		n = tip_down(n, cos(pitch), sin(pitch));
	} else {
		p *= board_fit;
	}
	// Keep the pin and foam on the actual release plane. Only the extending
	// fan transfers from that frame to booked horizontal heading.
	vec4 q = normalize(mix(board_turn, vec4(0.0,0.0,0.0,1.0), unfurl));
	VERTEX = twist(p, q);
	NORMAL = normalize(twist(n, q));
}

void fragment() {
	vec3 ink = COLOR.rgb;
	float metal = 0.67;
	float rough = 0.40;
	float veins = sin(27.0*drawing.x + 5.0*sin(9.0*drawing.z) + 17.0*drawing.y);
	float wash = cos(19.0*drawing.z + 7.0*drawing.y + 2.0*veins);
	float retreat = smoothstep(0.67, 1.0, phase);
	float threshold = 0.17 + 0.47*along + 0.14*wash + 0.10*veins;
	if (leaf > 0.5 && leaf < 1.5) {
		// A shallow celadon pooling in the scoop; the rolled porcelain rim
		// and ink-dark return are separate modelled faces, not a Fresnel halo.
		ink *= 0.94 + 0.045*veins + 0.035*wash;
		metal = 0.045;
		rough = 0.255 + 0.035*wash;
		threshold += 0.11;
	} else if (leaf > 1.5 && leaf < 2.5) {
		if (UV.x > smoothstep(0.19, 0.61, phase)) { discard; }
		metal = 0.0;
		rough = 0.46;
		threshold = 0.34 + 0.59*UV.x;
	} else {
		ink *= 0.95 + 0.05*wash;
		rough += 0.08*veins;
	}
	// Eat away from the backwash to the last high tooth. Remains an opaque
	// local object at every stage, even when the camera crosses the hinge.
	if (retreat > clamp(threshold, 0.035, 0.98) || -VERTEX.z < 0.32) { discard; }
	ALBEDO = ink;
	METALLIC = metal;
	ROUGHNESS = rough;
}

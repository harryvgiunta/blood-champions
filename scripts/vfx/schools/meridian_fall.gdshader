shader_type spatial;
render_mode cull_disabled, blend_mix, depth_prepass_alpha, diffuse_burley, specular_schlick_ggx;

uniform float phase : hint_range(0.0,1.0) = 0.0;
uniform float span = 1.5;
uniform float rise = 1.2;
uniform float clearance = 1.0;
uniform vec4 bronze : source_color = vec4(0.62,0.34,0.135,1.0);
uniform vec4 patina : source_color = vec4(0.14,0.30,0.28,1.0);
uniform vec4 filed : source_color = vec4(0.92,0.69,0.38,1.0);
uniform vec4 enamel : source_color = vec4(1.0,0.97,0.85,1.0);

varying float station;
varying float radial;
varying float head;

void vertex() {
	float part = UV2.x;
	bool moves = part > 2.5;
	bool jaw = part > 3.5;
	// Hang for a division, gather weight, run through the last divisions
	// and seat against the lower stop. The dial itself never spins.
	float drive = smoothstep(0.015,0.78,phase);
	head = 0.095 + 0.895*drive*drive;
	station = VERTEX.x + (moves ? head : 0.0);
	radial = VERTEX.y;
	if (jaw) {
		float split = smoothstep(0.10,0.38,phase)*(1.0-smoothstep(0.55,0.77,phase));
		float half_jaw = part > 4.5 ? 1.0 : -1.0;
		radial += 0.047*half_jaw*split;
		station += 0.008*half_jaw*split;
	}
	float angle = 1.84 - 2.27*station;
	float y_scale = angle >= 0.0 ? rise : min(rise,clearance*2.1);
	vec2 spoke = vec2(cos(angle),sin(angle));
	// Transport the bevel normals by the inverse transpose of the polar
	// mapping. A broad flat stays flat; only the filed shoulder flashes.
	vec3 du = vec3(spoke.y*span,-spoke.x*y_scale,0.0)*max(radial,0.001)*2.27;
	vec3 dr = vec3(spoke.x*span,spoke.y*y_scale,0.0);
	const vec3 DZ = vec3(0,0,1);
	NORMAL = normalize(NORMAL.x*cross(dr,DZ) + NORMAL.y*cross(DZ,du) + NORMAL.z*cross(du,dr));
	VERTEX = vec3(dr.xy*radial,VERTEX.z);
}

void fragment() {
	float part = UV2.x;
	bool limb = part < 0.5;
	bool pointer = part > 2.5 && part < 3.5;
	bool jaw = part > 3.5;
	float reveal = part > 2.5 ? 1.0 : 1.0-smoothstep(head-0.008,head+0.004,station);
	// Release the high sections first, keeping the middle open rather than
	// filling the disc with a flash when the index reaches bottom.
	float lifted = smoothstep(0.60,1.0,phase);
	float cover = reveal*(part > 2.5 ? 1.0 : smoothstep(lifted-0.12,lifted+0.008,station));
	if (cover < 0.01) { discard; }
	float fringe = abs(dot(normalize(NORMAL),VIEW));
	float oxides = smoothstep(0.22,0.87,0.5+0.27*sin(44.0*station + 6.0*radial) + 0.23*sin(25.0*radial - 17.0*station));
	float machining = 0.5 + 0.5*cos(radial*168.0 + sin(station*8.0));
	float recess = (1.0-smoothstep(0.005,0.018,abs(radial-0.92))) * float(limb);
	float lip = limb ? smoothstep(0.959,0.988,radial) : (pointer ? 0.27 : 0.69);
	vec3 alloy = mix(bronze.rgb,patina.rgb,0.45*oxides + 0.44*recess);
	alloy = mix(alloy,filed.rgb,lip*(0.72 + 0.28*fringe));
	float burnish = pow(max(0.0,1.0-abs(head-station)*6.8),3.0);
	ALBEDO = jaw ? enamel.rgb : alloy*(0.82+0.18*machining)*(1.0-0.33*recess);
	METALLIC = jaw ? 0.21 : 0.74;
	ROUGHNESS = jaw ? 0.25 : 0.44+0.13*oxides-0.16*lip;
	EMISSION = jaw ? enamel.rgb*1.42 : alloy*(0.24+0.21*lip+0.31*burnish);
	ALPHA = cover*(1.0-smoothstep(0.84,1.0,phase));
}

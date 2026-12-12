// Metres in world XZ: a travelling front reaches the grass, shrubs and tree
// fringe together, irrespective of the heading of each MultiMesh instance.
const vec2 BREEZE = vec2(0.9323, 0.3617);
float wind_pressure(vec2 xz, float clock) {
	float front = dot(xz, BREEZE);
	float eddy = dot(xz, vec2(-0.3617, 0.9323));
	float gust = sin(front * 0.29 - clock * 1.8 + 0.43 * sin(eddy * 0.37 - clock * 0.67));
	return 0.14 + 0.63 * gust + 0.42 * sin(front * 0.095 - clock * 0.64);
}

vec2 bend_axis(mat4 model) {
	return vec2(dot(normalize(model[0].xyz), vec3(BREEZE.x, 0.0, BREEZE.y)),
		dot(normalize(model[2].xyz), vec3(BREEZE.x, 0.0, BREEZE.y)));
}

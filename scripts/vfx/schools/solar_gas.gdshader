shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

// One batch for the luminous gas and the soot behind it; the physical cinders
// remain a separate depth-tested solid. Centers travel in the struck plane,
// while billowing gas rises in world up, even after a hit on a vertical wall.
uniform sampler2D flame : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D soot : source_color, filter_linear_mipmap, repeat_disable;
uniform float phase : hint_range(0.0, 1.0);
varying float medium;
varying float seed;
varying float life;
void vertex() {
	seed = UV2.y;
	medium = UV2.x;
	float t = clamp((phase - 0.12 * seed) / (1.0 - 0.12 * seed), 0.0, 1.0);
	life = t;
	float open = 1.0 - pow(1.0 - t, 4.0);
	float radius = length(MODEL_MATRIX[0].xyz);
	vec3 centre = VERTEX * open;
	centre.y += 0.1 + (0.12 + 0.30 * seed) * sin(PI * t);
	vec3 eye = (MODELVIEW_MATRIX * vec4(centre, 1.0)).xyz;
	eye += (VIEW_MATRIX * vec4(0., 1., 0., 0.)).xyz * radius * t * t * (0.22 + seed * 0.39);
	vec2 q = UV - vec2(0.5);
	float tilt = (seed - 0.5) * 0.9 + sin(seed * 19.0 + t * 6.0) * 0.13;
	float c = cos(tilt), s = sin(tilt);
	vec2 extent = medium < 0.5 ? vec2(1.13, 1.07) : vec2(0.80, 1.13);
	extent *= radius * (0.72 + 0.44 * seed) * (0.27 + (0.68 + 0.22 * t) * smoothstep(0.0,0.31,t));
	q *= extent;
	eye.xy += mat2(vec2(c,-s),vec2(s,c)) * q;
	VERTEX = eye;
}

void fragment() {
	float t = life;
	float time = seed * 5.7 + t * (medium < 0.5 ? 6.5 : 12.0);
	float index = mod(floor(time), 8.0);
	vec2 uv = clamp(UV,vec2(0.005),vec2(0.995));
	vec2 a = vec2((uv.x + index) * 0.125, uv.y);
	vec2 b = vec2((uv.x + mod(index + 1.,8.)) * 0.125, uv.y);
	float f = smoothstep(0.,1.,fract(time));
	float alpha;
	if (medium < 0.5) {
		vec4 smoke = mix(texture(soot,a),texture(soot,b),f);
		// A brief orange underlight rolls to rusty smoke, not white patches
		// outlined in black. The scanned brush already contains edge falloff.
		float incandescent = (1.0 - smoothstep(0.25,0.87,t)) * smoothstep(0.16,0.78,smoke.a) * (0.60+0.40*uv.y);
		vec3 cooler = mix(vec3(0.115,0.085,0.112), vec3(0.38,0.31,0.29), smoke.a);
		vec3 heat = mix(vec3(0.69,0.15,0.035), vec3(1.0,0.52,0.12),incandescent);
		ALBEDO = mix(cooler,heat,incandescent);
		alpha = smoke.a * 0.84 * smoothstep(0.025,0.18,t) * (1.0-smoothstep(0.72,1.0,t));
	} else {
		vec4 gas = mix(texture(flame,a),texture(flame,b),f);
		float heat = clamp(gas.g * 1.18 + gas.a * 0.20 - t * 0.085,0.,1.);
		vec3 base = mix(vec3(0.72,0.11,0.02),vec3(1.0,0.55,0.07),smoothstep(0.12,0.66,heat));
		ALBEDO = mix(base,vec3(1.,0.87,0.48),smoothstep(0.6,0.85,heat));
		float heel = 1.0-smoothstep(0.82,1.0,uv.y);
		alpha = gas.a * heel * 1.39 * smoothstep(0.0,0.09,t) * (1.0-smoothstep(0.42+0.1*seed,0.95,t));
	}
	if (alpha < 0.004) discard;
	ALPHA = clamp(alpha,0.,0.95);
}

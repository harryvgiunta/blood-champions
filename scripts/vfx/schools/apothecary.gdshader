shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform bool linen = true;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform float wind;

vec2 turn2(vec2 a, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return vec2(c * a.x - s * a.y, s * a.x + c * a.y);
}

void vertex() {
	if (linen) {
		// The last palm's width is still curled back on itself when the hand
		// lifts. Move the tangent point along the seated band: each station
		// straightens out of the little roll before it bears on the sleeve.
		float brace = smoothstep(0.0, 0.12, phase);
		float press = smoothstep(0.13, 0.52, phase);
		float contact = mix(0.859 - 0.008 * brace, 1.0, press);
		float d = max(UV.x - contact, 0.0) * wind;
		if (d > 0.0) {
			float bed = UV2.y;
			float roll = 0.020 + 0.009 * press;
			float curl = d * bed / roll;
			vec2 anchor = turn2(normalize(VERTEX.xz), -d);
			vec2 tangent = vec2(-anchor.y, anchor.x);
			vec2 facing = turn2(anchor, -curl);
			float thickness = length(VERTEX.xz) - bed;
			VERTEX.xz = anchor * (bed + roll * (1.0 - cos(curl)))
				+ tangent * (roll * sin(curl)) + thickness * facing;
			NORMAL.xz = turn2(NORMAL.xz, -d - curl);
		}
		// The bias-cut end gives a little after the pull, then stays flat. At
		// retirement it seats into the sleeve, never fades to gauzy wire.
		float spring = smoothstep(0.46, 0.54, phase) * (1.0 - smoothstep(0.54, 0.69, phase));
		VERTEX.xz *= 1.0 - 0.036 * spring * smoothstep(0.52, 0.97, UV.x);
		VERTEX.xz *= 1.0 - 0.89 * smoothstep(0.77 + UV.x * 0.04, 1.0, phase);
	} else {
		// Surface tension releases the last shallow mouthful, not a stream
		// down the jerkin. The wet lip folds inward by only a few millimetres.
		float take = smoothstep(0.05, 0.46, phase);
		float tilt = 0.23 * sin(2.0 * PI * take) * (1.0 - take);
		VERTEX.yz = turn2(VERTEX.yz, tilt);
		NORMAL.yz = turn2(NORMAL.yz, tilt);
		VERTEX *= 1.0 - take;
		VERTEX.z -= take * 0.009;
	}
}

void fragment() {
	if (linen) {
		// Alternating under/over yarn, then a wider slub along the warp. Fade
		// each frequency independently before minification turns it to grit.
		vec2 yarn = vec2(UV.x * 206.0 + 0.12 * sin(8.0 * UV.y), UV.y * 26.0 + 0.38 * sin(35.0 * UV.x));
		vec2 lod = vec2(1.0) - smoothstep(vec2(0.15), vec2(0.48), fwidth(yarn));
		vec2 thread = cos(TAU * yarn) * lod;
		float basket = sin(PI * yarn.x) * sin(PI * yarn.y) * lod.x * lod.y;
		float relief = mix(thread.x, thread.y, 0.5 + 0.5 * basket);
		float slub = sin(UV.y * 23.0 + 2.1 * sin(7.0 * UV.x)) * sin(17.0 * UV.x + UV.y);
		float edge = min(UV.y, 1.0 - UV.y);
		float fold = smoothstep(0.012, 0.10, edge);
		vec3 flax = mix(vec3(0.51, 0.435, 0.315), vec3(0.76, 0.705, 0.555), fold);
		ALBEDO = flax * (1.0 - UV2.x * 0.23) * (0.98 + 0.10 * relief + 0.045 * slub);
		ROUGHNESS = 0.91 - 0.043 * relief;
		SPECULAR = 0.19;
		// Yarn-scale relief lives in the facet's tangent plane. Use the
		// resolved height only: no hardcoded world-light direction or glow.
		vec2 slope = -TAU * sin(TAU * yarn) * lod * vec2(0.5 - 0.5 * basket, 0.5 + 0.5 * basket);
		vec3 dx = dFdx(VERTEX);
		vec3 dy = dFdy(VERTEX);
		vec3 tx = cross(dy, NORMAL);
		vec3 ty = cross(NORMAL, dx);
		float det = dot(dx, tx);
		vec3 bump = dot(slope, dFdx(yarn)) * tx + dot(slope, dFdy(yarn)) * ty;
		NORMAL = normalize(NORMAL - 0.00012 * sign(det) * bump / max(abs(det), 1e-8));
	} else {
		float shallow = smoothstep(0.28, 0.79, UV2.y);
		float lip = 1.0 - smoothstep(0.04, 0.24, abs(UV2.y - 0.55));
		ALBEDO = mix(vec3(0.19, 0.038, 0.029), vec3(0.61, 0.17, 0.063), shallow);
		ROUGHNESS = mix(0.21, 0.105, lip);
		SPECULAR = 0.67;
	}
}

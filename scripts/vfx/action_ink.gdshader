shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

// The topology IS the performance. No screen/depth copy, floor projection or
// per-action shader variant. A page may mix ribbon selvedges, solid chipped
// facets and rolling smoke without sorting a dozen transparent child meshes.
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform bool sustained = false;
uniform bool instant_onset = false;
uniform bool solar_column = false;
uniform float birth = 1.0;
uniform sampler2D powder : filter_linear_mipmap, repeat_disable;
varying float kind;
varying float heat;
varying float life;
varying float alive;
varying float facet;
varying float dye;
varying float ray_lobe;

void vertex() {
	kind = CUSTOM0.w;
	heat = CUSTOM1.w;
	float span = max(0.025, UV2.y - UV2.x);
	float p = (phase - UV2.x) / span;
	life = clamp(p, 0.0, 1.0);
	float enter = smoothstep(-0.045, 0.075, p);
	if (instant_onset && UV2.x <= 0.001) { enter = 1.0; }
	float exit = 1.0 - smoothstep(0.68, 1.0, p);
	alive = enter * exit;
	// Persistent shafts/vests retain their unbroken spine across the cycle.
	// Motion still plays on wisps, flying teeth and sparks within that spine.
	bool still = dot(CUSTOM0.xyz, CUSTOM0.xyz)+dot(CUSTOM1.xyz, CUSTOM1.xyz)<0.000001;
	if (sustained && still && UV2.x < 0.001 && UV2.y > 0.999) { alive = 1.0; }
	alive *= birth;
	ray_lobe = 0.0;
	if (solar_column) {
		// Keep both solved ends fixed. Only the flame's cross section
		// compresses and rolls along the actual length of this cast.
		float z = -VERTEX.z;
		float a = atan(VERTEX.y, VERTEX.x + 0.00001);
		float t = TIME * 5.7;
		ray_lobe = 0.54*sin(27.0*z-t*1.6+2.0*a) + 0.30*sin(15.0*z-t+5.0*a) + 0.16*cos(43.0*z-2.3*t-a);
		VERTEX.xy *= 0.84 + 0.24*ray_lobe + 0.13*cos(16.0*z-t*2.2);
	}
	VERTEX += CUSTOM0.xyz * (1.0 - pow(1.0-life, 1.65)) + CUSTOM1.xyz * sin(PI*life);
	facet = 0.54+0.46*abs(dot(normalize(MODEL_NORMAL_MATRIX*NORMAL),normalize(vec3(0.39,0.8,0.42))));
	dye = dot(VERTEX, vec3(1.4, 2.2, 3.5));
	if (kind > 1.5) {
		// Smoke diameters are physical; never inherit the stretched length of
		// a ray. Keep the receiving surface's depth/occlusion at this centre.
		vec4 center = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
		float size = heat * (0.42 + 0.82 * life) * min(1.0,length(MODEL_MATRIX[0].xyz));
		center.xy += (UV-0.5) * vec2(1.0,-1.0) * size;
		POSITION = PROJECTION_MATRIX * center;
	} else {
		POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX,1.0);
	}
}
void fragment() {
	float alpha = COLOR.a * alive;
	vec3 col = COLOR.rgb;
	if (kind > 1.5) {
		float fog = texture(powder,UV).a;
		alpha *= fog * (0.98 - 0.26*life);
		col *= 0.68 + 0.42*fog;
	} else if (kind > 0.5) {
		float crosswise = abs(2.0*UV.y-1.0);
		float strand = 1.0-smoothstep(0.08,0.31,crosswise);
		float etched = 0.88+0.12*sin(UV.x*23.0-dye*2.7-life*7.6);
		col *= 0.58 + 0.60*(1.0-crosswise);
		col = mix(col,vec3(1.0,0.97,0.89),clamp(heat*0.72*strand,0.0,0.94));
		alpha *= (1.0-smoothstep(0.79,1.0,crosswise))*etched;
	} else {
		col *= mix(facet,1.0,clamp(heat,0.0,1.0));
		col += col * (0.28*heat);
	}
	if (solar_column) {
		float churn = 0.5 + 0.5 * ray_lobe;
		if (col.b < 0.55 && col.g < 0.72) {
			alpha *= 0.32 + 0.62 * smoothstep(0.18,0.77,churn);
			col *= 0.72 + 0.60 * churn;
		} else {
			col = mix(vec3(1.0,0.73,0.32),vec3(1.0,0.99,0.92),0.68+0.32*churn);
		}
	}
	ALBEDO = col;
	ALPHA = clamp(alpha,0.0,1.0);
}

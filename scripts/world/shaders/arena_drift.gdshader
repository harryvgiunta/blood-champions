shader_type spatial;
// One batch per stage, all flight on the GPU. Stationary local origins are
// either the canopy's drip line or one of the four cressets in the pit.
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
#include "woodwind.gdshaderinc"
uniform bool sparks = false;
varying float fade;

void vertex() {
	float phase = COLOR.a;
	float t = TIME * (sparks ? 0.39 : 0.11) + phase;
	float age = fract(t);
	float spin = t * 12.56637 + phase * 51.0;
	float gust = wind_pressure(MODEL_MATRIX[3].xz, TIME);
	fade = smoothstep(0.0, 0.18, age) * (1.0 - smoothstep(0.72, 1.0, age));
	vec3 motion;
	if (sparks) {
		motion = vec3(0.33 * sin(spin) + age * 1.4, 3.1 * age, 0.32 * cos(spin));
	} else {
		motion = vec3(0.48 * cos(spin), -age * 6.9 + 0.19 * sin(spin), 0.64 * sin(spin));
		motion.xz += BREEZE * (4.0 * age + gust * 0.44);
	}
	// Rotate the little blades around their own centre, not their emitter.
	VERTEX.xy = mat2(vec2(cos(spin), sin(spin)), vec2(-sin(spin), cos(spin))) * VERTEX.xy;
	VERTEX = mat3(INV_VIEW_MATRIX) * VERTEX + motion;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float width = 1.0 - p.y * p.y;
	float vein = p.x - 0.18 * width;
	float blade = 1.0 - smoothstep(0.0, 0.24, abs(vein) - width * 0.61);
	ALBEDO = COLOR.rgb * (vein > 0.0 ? 1.06 : 0.83);
	ALPHA = fade * blade;
	if (sparks) {
		ALBEDO = COLOR.rgb * 2.1;
		ALPHA = fade * (1.0 - smoothstep(0.0, 1.0, length(p)));
	}
}

shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
#include "res://scripts/roguelite/portal_storm.gdshaderinc"

uniform vec3 pigment : source_color;
uniform float phase;
varying vec3 local_eye;

void vertex() {
	local_eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz - VERTEX;
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(2.0, 2.17) + vec2(0.0, 0.08);
	ALBEDO = thunderhead(p, local_eye, pigment, TIME, phase);
}

shader_type spatial;
// The winding trail and its three apparitions are one painted exposure.
// Pull them through the arch at different speeds without a second live world.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

#include "res://scripts/roguelite/portal_storm.gdshaderinc"
uniform sampler2D brush_grain : repeat_enable, filter_linear_mipmap;
uniform sampler2D vision : source_color, repeat_disable, filter_linear_mipmap_anisotropic;
uniform vec3 foam : source_color = vec3(0.45, 0.97, 1.0);
varying vec3 local_eye;

void vertex() {
	local_eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz - VERTEX;
}

void fragment() {
	float r = UV2.x; // Actual distance to the carved rim, including the flat sill.
	float t = TIME * 1.21;
	// The arch is 3.65 by 4.20 metres, with V rising from the floor. Leave
	// room on the plate for the current and the view from either jamb.
	vec2 p = (UV - 0.5) * vec2(0.80, -0.92);
	p += normalize(local_eye).xy * vec2(-0.064, 0.052) * (1.0 - r * r);
	float d = length(p);
	vec3 grain = texture(brush_grain, 1.8 * p + vec2(0.053, -0.082) * t).rgb;
	float pull = smoothstep(0.02, 0.28, d) * (1.0 - 0.78 * smoothstep(0.75, 1.0, r));
	float turn = 0.148 * sin(t - 8.0 * d) + 0.054 * sin(13.0 * d + t * 0.63);
	turn = (turn + 0.063 * (grain.r - 0.5)) * pull;
	vec2 flow = p * cos(turn) + vec2(-p.y, p.x) * sin(turn);
	flow *= 1.0 + 0.033 * pull * sin(19.0 * d - t);
	vec3 ink = texture(vision, 0.5 + flow).rgb;

	// A glint runs out along a spiral, through the boughs into the seal.
	float phase = t * 0.74 + d * 8.0;
	float sweep = max(0.0, dot(p, vec2(cos(phase), sin(phase))) / max(d, 0.01));
	float thread = 0.5 + 0.5 * sin(131.0 * d - 3.2 * t + 7.0 * grain.g);
	ink += foam * (0.04 + 0.24 * thread * thread) * pow(sweep, 6.0) * pull;
	float edge = r + 0.043 * (grain.r - 0.5);
	float wave = 0.5 + 0.5 * sin(128.0 * edge + t + grain.g * 6.0);
	ink = mix(ink, vec3(0.01, 0.27, 0.48), 0.48 * smoothstep(0.71, 0.94, edge));
	ink += foam * (0.55 + wave * wave + grain.b) * smoothstep(0.81, 0.97, edge);
	// Leave the distant trail visible through gaps in the compass's storm.
	vec2 sky = (UV - vec2(0.5, 0.46)) * vec2(2.3, -2.52);
	vec3 vapour = thunderhead(sky, local_eye, foam, TIME, 1.93);
	float clear = smoothstep(0.24, 0.59, length(sky));
	ALBEDO = mix(ink * (0.28 + 0.72 * clear), vapour, (0.76 - 0.31 * clear) * (1.0 - smoothstep(0.68, 0.96, r)));
	ALPHA = 1.0 - smoothstep(0.968, 1.0, r);
}

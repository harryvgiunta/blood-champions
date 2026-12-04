shader_type spatial;
// Authored flame cards for the village firepit and the forest camp.
//
// The 2x2 atlas holds four hand-drawn tongues. Every card cross-fades between
// two neighbouring cells so the fire morphs continuously instead of stepping
// through four stills. Two travelling ripples bend the body and flutter its tip;
// the atlas phase and breathing brightness are constant across each seeded card.
// Fade from the foot in card space: this works on a tilted hand torch as well as
// a merged bonfire, without asking the renderer to copy the scene depth.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

uniform sampler2D albedo_texture : source_color, filter_linear, repeat_disable;
// Tongues per second: how fast the fire walks through the atlas.
uniform float frame_rate = 6.5;
// Multiplier on the authored tongue colour; the filmic tonemap turns the core
// white and leaves the tips orange.
uniform float glow = 1.32;
// How far the travelling waves lean a tongue, in card widths.
uniform float waver = 0.22;
uniform float warp_scale = 2.1;
uniform float rise_speed = 0.85;
// Global breathing of the whole fire, on top of the per-card motion.
uniform float flicker = 0.16;
// Fraction of the card height that feathers into the fuel bed.
uniform float foot_fade : hint_range(0.01, 0.3) = 0.10;
uniform vec3 hot_color : source_color = vec3(1.0, 0.88, 0.62);
uniform vec3 cool_color : source_color = vec3(1.0, 0.40, 0.10);

varying vec4 cell_origins;
varying vec2 wave_phase;
varying float morph;
varying float brightness;

// The 512 px atlas pastes four 232 px cells with a 16 px gutter on each side, so
// a cell is 0.453 of the atlas, not half: sampling a 0.5 span reaches into the
// neighbouring tongue and the gutter, which is what draws rectangle edges across
// a flame.
const float CELL_SPAN = 0.453125;
vec2 cell_origin(float frame) {
	return (vec2(16.0) + 248.0 * vec2(mod(frame, 2.0), floor(frame / 2.0))) / 512.0;
}

void vertex() {
	float seed = COLOR.r * 6.2831853;
	float tick = TIME * frame_rate + COLOR.r * 4.0;
	float frame = mod(floor(tick), 4.0);
	cell_origins = vec4(cell_origin(frame), cell_origin(mod(frame + 1.0, 4.0)));
	morph = smoothstep(0.28, 1.0, fract(tick));
	wave_phase = mod(seed * vec2(1.0, 2.7) - TIME * rise_speed * vec2(5.1, 8.7), vec2(6.2831853));
	brightness = glow * (1.0 + flicker * (sin(TIME * 8.3 + seed) * 0.6 + sin(TIME * 13.9 + seed * 1.7) * 0.4));
}

void fragment() {
	// The bake's V runs down from the tip: leave the coal bed anchored, bend the tip.
	float lift = clamp(1.0 - UV.y, 0.0, 1.0);
	float lean = sin(wave_phase.x + lift * warp_scale * 2.4);
	float flutter = sin(wave_phase.y + (lift * 4.6 + UV.x * 1.3) * warp_scale);
	vec2 warped = UV + lift * vec2(waver * (0.45 * lean + 0.16 * flutter), 0.018 * flutter);
	warped = clamp(warped, vec2(0.002), vec2(0.998)) * CELL_SPAN;
	vec4 tex = mix(texture(albedo_texture, cell_origins.xy + warped),
		texture(albedo_texture, cell_origins.zw + warped), morph);

	// Heat down the tongue: white-hot where the fuel sits, deep orange at the tip.
	vec3 ramp = mix(hot_color, cool_color, smoothstep(0.12, 1.0, lift));
	ALBEDO = tex.rgb * mix(vec3(1.0), ramp, 0.35) * brightness;
	ALPHA = tex.a * smoothstep(0.0, foot_fade, lift);
}

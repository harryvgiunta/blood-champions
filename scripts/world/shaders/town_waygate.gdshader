shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// The other side of the threshold: one recessed surface, not alpha cards.
// UV goes up from the sill; UV2.x travels from the vanishing point to the cut stone.
uniform vec4 night : source_color = vec4(0.065, 0.115, 0.22, 1.0);
uniform vec4 water : source_color = vec4(0.15, 0.41, 0.48, 1.0);
uniform vec4 haze : source_color = vec4(0.46, 0.73, 0.71, 1.0);
uniform vec4 sun : source_color = vec4(0.91, 0.78, 0.53, 1.0);
uniform sampler2D brush_grain : repeat_enable, filter_linear_mipmap;
varying vec3 local_eye;

void vertex() {
	local_eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz - VERTEX;
}

float ridge(float x) {
	return 0.49 * sin(x) + 0.23 * sin(2.6*x + 1.0) + 0.17 * sin(4.2*x - 2.0) + 0.11 * sin(8.7*x);
}

void fragment() {
	float r = UV2.x;
	vec2 eye = normalize(local_eye).xy;
	vec2 p = UV + eye * vec2(-0.115, -0.06) * (1.0 - r*r);
	float t = TIME * 0.22;
	float y = p.y - 0.46;
	vec4 grain = texture(brush_grain, p * vec2(1.4, 3.2));
	vec3 ink = mix(haze.rgb, night.rgb, smoothstep(-0.02, 0.50, y));
	ink = mix(ink, sun.rgb, 0.57 * exp(-10.0 * abs(y)));

	// Broad swept strokes bend into a curl above the distant pass. The crest
	// breaks into shorter flecks, rather than tracing closed neon rings.
	vec2 d = (p - vec2(0.62, 0.69)) * vec2(1.0, 1.55);
	float a = atan(d.y, d.x + 0.00001);
	float l = length(d);
	float phase = l * 39.0 + 2.0*a + 1.1*sin(a + l*4.0) - t + (grain.r-0.5)*0.75;
	float brush = smoothstep(0.12, 0.87, cos(phase)) * (0.54 + 0.46*sin(a - l*9.0));
	float taper = smoothstep(0.012, 0.10, l) * (1.0 - smoothstep(0.24, 0.62, l));
	ink = mix(ink, haze.rgb, brush * taper * smoothstep(0.015, 0.12, y) * 0.62);
	float moon = (1.0 - smoothstep(0.044, 0.049, l)) * smoothstep(0.036, 0.041, length(d - vec2(0.018, 0.014)));
	ink = mix(ink, sun.rgb, moon);

	float far_bank = 0.474 + 0.024*ridge(p.x*16.0) + 0.052*abs(2.0*p.x - 1.0);
	float near_bank = 0.433 + 0.036*ridge(p.x*11.0 + eye.x*0.10) + 0.09*pow(abs(2.0*p.x - 1.05), 1.6);
	ink = mix(mix(water.rgb, haze.rgb, 0.43), ink, smoothstep(far_bank-0.004, far_bank+0.004, p.y));
	// Bands of mist between the two ridges. The near shore has little
	// wind-bent firs and patches of exposed shale, not one flat blue fill.
	float tooth = 1.0-abs(fract(p.x*39.0 + grain.b*0.3)*2.0-1.0);
	float treeline = near_bank + tooth*(0.006 + 0.020*grain.g);
	float mist = smoothstep(0.0, 0.045, far_bank-p.y);
	ink = mix(ink, haze.rgb, mist*0.23);
	float ledge = smoothstep(0.46, 0.57, grain.g + (grain.a-0.5)*0.28);
	vec3 shale = mix(night.rgb, water.rgb, 0.38 + 0.24*ledge);
	ink = mix(shale, ink, smoothstep(treeline-0.003, treeline+0.003, p.y));
	// A winding current opens out at our feet, shrinking to a single stroke
	// on the skyline. Thin bars travel down it like light on steps.
	float depth = clamp((0.438-p.y)/0.44, 0.0, 1.0);
	float axis = 0.51 + depth*(0.048 + 0.12*sin(depth*7.5 - 1.2));
	float banks = abs(p.x-axis)/(0.006 + 0.36*depth*depth);
	float path = (1.0-smoothstep(0.87, 1.05, banks)) * smoothstep(0.0, 0.015, depth);
	float ripple = smoothstep(0.70, 0.99, sin(29.0*log(1.0+depth*3.0) + banks*1.8 + t));
	float glint = smoothstep(0.55, 0.70, grain.r) * ripple * (1.0-depth);
	vec3 current = mix(water.rgb, haze.rgb, 0.33 + 0.45*ripple);
	ink = mix(ink, mix(current, sun.rgb, glint*0.50), path);
	float lip = smoothstep(0.87, 0.96, r);
	ink = mix(ink, haze.rgb, lip * 0.47);
	ALBEDO = ink;
	ALPHA = (0.94 - 0.09*lip) * (1.0-smoothstep(0.956, 1.0, r));
}

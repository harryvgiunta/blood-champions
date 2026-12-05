// Cast-local seconds from set_ray_heat; y is distance from the socket, not UV.
uniform float burn_age = 0.0;

// An ignition crest followed by shorter bellows strokes. Moving the wall
// closer clips the train without rescaling its spacing or restarting it.
float heat_stroke(float y) {
	float behind = 13.5 * burn_age - y;
	float wake = fract(max(behind, 0.0) / 3.6);
	float crest = smoothstep(0.0, 0.055, wake) * (1.0 - smoothstep(0.055, 0.32, wake));
	float ignition = 1.0 - smoothstep(0.0, 0.85, abs(behind));
	return max(ignition, crest);
}

extends RefCounted
## Frame durations in microseconds. Only presentation code rounds the results.

static func summarize(usec: PackedInt64Array) -> Dictionary:
	var frames := usec.size()
	if frames == 0:
		return {"frames": 0, "mean_ms": 0.0, "fps": 0.0, "p50_ms": 0.0,
			"p95_ms": 0.0, "p99_ms": 0.0, "worst_ms": 0.0, "over_16_67": 0, "over_33_33": 0}

	var ordered := usec.duplicate()
	ordered.sort()
	var elapsed := 0.0
	var over_60 := 0
	var over_30 := 0
	for duration in ordered:
		elapsed += duration
		# Durations are integral: 16667 us exceeds 1/60 s, 33333 us does not exceed 1/30 s.
		if duration > 16666:
			over_60 += 1
		if duration > 33333:
			over_30 += 1
	return {
		"frames": frames,
		"mean_ms": float(elapsed) / frames / 1000.0,
		"fps": frames * 1000000.0 / elapsed if elapsed > 0 else 0.0,
		"p50_ms": ordered[ceili(frames * 50 / 100.0) - 1] / 1000.0,
		"p95_ms": ordered[ceili(frames * 95 / 100.0) - 1] / 1000.0,
		"p99_ms": ordered[ceili(frames * 99 / 100.0) - 1] / 1000.0,
		"worst_ms": ordered[frames - 1] / 1000.0,
		"over_16_67": over_60,
		"over_33_33": over_30,
	}

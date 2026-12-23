class_name TimingStats
extends RefCounted
## Order statistics for timing samples, shared by tools/bench.sh and the in-game perf panel.


static func summarize(samples: PackedFloat64Array) -> Dictionary:
	if samples.is_empty():
		return {"median": 0.0, "p95": 0.0, "p99": 0.0, "mean": 0.0, "max": 0.0}
	var sorted := samples.duplicate()
	sorted.sort()
	var total := 0.0
	for v in sorted:
		total += v
	return {
		"median": percentile(sorted, 0.5),
		"p95": percentile(sorted, 0.95),
		"p99": percentile(sorted, 0.99),
		"mean": total / sorted.size(),
		"max": sorted[sorted.size() - 1],
	}


## Nearest-rank percentile of an already sorted array.
static func percentile(sorted: PackedFloat64Array, q: float) -> float:
	var rank := clampi(ceili(q * sorted.size()) - 1, 0, sorted.size() - 1)
	return sorted[rank]

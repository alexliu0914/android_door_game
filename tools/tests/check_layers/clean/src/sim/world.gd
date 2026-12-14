class_name SimWorldFixture
extends RefCounted

var rng := SimRng.new()
var input_offset: float = 0.0
var time_scale: float = 1.0


func step(simulated_time: float) -> float:
	return rng.next_float() * simulated_time * time_scale + input_offset

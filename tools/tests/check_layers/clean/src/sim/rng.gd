class_name SimRng
extends RefCounted
## Comments may mention Input.get_axis(), randf() or get_tree() freely.

var _rng := RandomNumberGenerator.new()


func next_float() -> float:
	return _rng.randf()  # a method on the wrapped generator, not the global randf()

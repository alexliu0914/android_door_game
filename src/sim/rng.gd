class_name SimRng
extends RefCounted
## The only source of gameplay randomness (CLAUDE.md rule 4). One generator per purpose, so a
## system that draws more or fewer numbers does not shift any other system's results.

enum Stream { SPAWN, ENEMY, GATE, CRIT, SCHEDULE, BOSS }

const STREAM_COUNT := 6
# SplitMix64 constants written as signed 64-bit values (GDScript ints are signed).
const GOLDEN := -7046029254386353131
const MIX_A := -4658895280553007687
const MIX_B := -7723592293110705685

var _streams: Array[RandomNumberGenerator] = []


func _init(run_seed: int) -> void:
	for stream in STREAM_COUNT:
		var generator := RandomNumberGenerator.new()
		generator.seed = mix(run_seed + (stream + 1) * GOLDEN)
		_streams.append(generator)


## SplitMix64 finaliser; >> is arithmetic in GDScript, so the shifted bits are masked.
static func mix(value: int) -> int:
	var z := value
	z = (z ^ ((z >> 30) & 0x3FFFFFFFF)) * MIX_A
	z = (z ^ ((z >> 27) & 0x1FFFFFFFFF)) * MIX_B
	return z ^ ((z >> 31) & 0x1FFFFFFFF)


func next_float(stream: Stream) -> float:
	return _streams[stream].randf()


func range_float(stream: Stream, low: float, high: float) -> float:
	return _streams[stream].randf_range(low, high)


func range_int(stream: Stream, low: int, high: int) -> int:
	return _streams[stream].randi_range(low, high)


func stream_state(stream: Stream) -> int:
	return _streams[stream].state

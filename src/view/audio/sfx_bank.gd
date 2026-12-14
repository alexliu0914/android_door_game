class_name SfxBank
extends RefCounted
## Placeholder sounds synthesised at startup, so P1 ships no third-party audio (licensing is
## settled in P7). Deterministic: a fixed seed gives the same samples every launch.

const MIX_RATE := 22050


## Short noise crack with a low thump: one shot of a rifle volley.
static func gunshot() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var length := int(MIX_RATE * 0.08)
	var samples := PackedFloat32Array()
	samples.resize(length)
	for i in length:
		var t := float(i) / MIX_RATE
		var noise := rng.randf_range(-1.0, 1.0) * exp(-t * 70.0)
		var thump := sin(TAU * 110.0 * t) * exp(-t * 40.0)
		samples[i] = 0.55 * noise + 0.45 * thump
	return _to_wav(samples)


## Falling chirp with a little grit: an enemy breaking apart.
static func kill() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var length := int(MIX_RATE * 0.16)
	var samples := PackedFloat32Array()
	samples.resize(length)
	var phase := 0.0
	for i in length:
		var t := float(i) / MIX_RATE
		var freq := lerpf(900.0, 180.0, t / 0.16)
		phase += TAU * freq / MIX_RATE
		var tone := signf(sin(phase)) * 0.5 + sin(phase) * 0.5
		var grit := rng.randf_range(-1.0, 1.0) * 0.3
		samples[i] = (tone * 0.7 + grit) * exp(-t * 18.0)
	return _to_wav(samples)


## Bright rising three-note arpeggio: a gate that helps.
static func gate_good() -> AudioStreamWAV:
	var length := int(MIX_RATE * 0.3)
	var samples := PackedFloat32Array()
	samples.resize(length)
	var notes := [523.25, 659.25, 783.99]
	for i in length:
		var t := float(i) / MIX_RATE
		var k := mini(int(t / 0.08), notes.size() - 1)
		var local := t - k * 0.08
		var tone := sin(TAU * notes[k] * t) * 0.7 + sin(TAU * notes[k] * 2.0 * t) * 0.2
		samples[i] = tone * exp(-local * 9.0) * minf(1.0, (0.3 - t) * 12.0)
	return _to_wav(samples)


## Low falling buzz: a gate that costs soldiers.
static func gate_bad() -> AudioStreamWAV:
	var length := int(MIX_RATE * 0.28)
	var samples := PackedFloat32Array()
	samples.resize(length)
	var phase := 0.0
	for i in length:
		var t := float(i) / MIX_RATE
		phase += TAU * lerpf(240.0, 80.0, t / 0.28) / MIX_RATE
		var saw := fmod(phase / TAU, 1.0) * 2.0 - 1.0
		samples[i] = (saw * 0.6 + signf(sin(phase * 0.5)) * 0.3) * exp(-t * 7.0)
	return _to_wav(samples)


## Dry click: a growth gate gained a level.
static func gate_tick() -> AudioStreamWAV:
	var length := int(MIX_RATE * 0.06)
	var samples := PackedFloat32Array()
	samples.resize(length)
	for i in length:
		var t := float(i) / MIX_RATE
		samples[i] = (sin(TAU * 1500.0 * t) * 0.7 + sin(TAU * 2250.0 * t) * 0.3) * exp(-t * 90.0)
	return _to_wav(samples)


## Soft thump: new soldiers land.
static func landing() -> AudioStreamWAV:
	var length := int(MIX_RATE * 0.14)
	var samples := PackedFloat32Array()
	samples.resize(length)
	var phase := 0.0
	for i in length:
		var t := float(i) / MIX_RATE
		phase += TAU * lerpf(260.0, 90.0, minf(t / 0.12, 1.0)) / MIX_RATE
		samples[i] = sin(phase) * exp(-t * 22.0)
	return _to_wav(samples)


static func _to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	return wav

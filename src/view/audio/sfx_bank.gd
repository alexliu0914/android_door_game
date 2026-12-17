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


## Wooden crack with a bright ping: a supply crate broke open.
static func crate_break() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var samples := _blank(0.22)
	for i in samples.size():
		var t := float(i) / MIX_RATE
		var crack := rng.randf_range(-1.0, 1.0) * exp(-t * 45.0)
		var ping := sin(TAU * 1320.0 * t) * exp(-t * 14.0)
		samples[i] = 0.6 * crack + 0.4 * ping
	return _to_wav(samples)


## Glassy shatter: a gate's seal broke.
static func seal_break() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 37
	var samples := _blank(0.3)
	for i in samples.size():
		var t := float(i) / MIX_RATE
		var shards := rng.randf_range(-1.0, 1.0) * exp(-t * 16.0)
		var ring := (sin(TAU * 2100.0 * t) + sin(TAU * 2830.0 * t)) * 0.5 * exp(-t * 10.0)
		samples[i] = 0.55 * shards + 0.45 * ring
	return _to_wav(samples)


## Muffled thud: a sealed gate was passed and gave nothing.
static func dull() -> AudioStreamWAV:
	var samples := _blank(0.18)
	for i in samples.size():
		var t := float(i) / MIX_RATE
		samples[i] = sin(TAU * lerpf(150.0, 60.0, t / 0.18) * t) * exp(-t * 20.0)
	return _to_wav(samples)


## Two-tone alarm: the boss is about to charge.
static func warning() -> AudioStreamWAV:
	var samples := _blank(0.3)
	for i in samples.size():
		var t := float(i) / MIX_RATE
		var freq := 880.0 if int(t / 0.075) % 2 == 0 else 660.0
		samples[i] = signf(sin(TAU * freq * t)) * 0.5 * minf(1.0, (0.3 - t) * 20.0)
	return _to_wav(samples)


## Heavy boom: the boss's charge ploughed through the squad.
static func boom() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var samples := _blank(0.3)
	var phase := 0.0
	for i in samples.size():
		var t := float(i) / MIX_RATE
		phase += TAU * lerpf(120.0, 40.0, t / 0.3) / MIX_RATE
		var rumble := rng.randf_range(-1.0, 1.0) * exp(-t * 12.0)
		samples[i] = (0.7 * sin(phase) + 0.4 * rumble) * exp(-t * 6.0)
	return _to_wav(samples)


## Long low blast with a noisy crack on top: an explosive barrel went off (P3-17).
static func explosion() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 43
	var samples := _blank(0.5)
	var phase := 0.0
	var noise := 0.0
	for i in samples.size():
		var t := float(i) / MIX_RATE
		phase += TAU * lerpf(90.0, 30.0, t / 0.5) / MIX_RATE
		# Low-passed noise for the rumble, so it booms rather than hisses.
		noise = lerpf(noise, rng.randf_range(-1.0, 1.0), 0.15)
		var crack := rng.randf_range(-1.0, 1.0) * exp(-t * 60.0)
		samples[i] = (0.6 * sin(phase) + 1.2 * noise) * exp(-t * 5.0) + 0.5 * crack
	return _to_wav(samples)


## Metallic snap with a wet thud: spikes caught soldiers (P3-16).
static func spike() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 47
	var samples := _blank(0.2)
	for i in samples.size():
		var t := float(i) / MIX_RATE
		var snap := (sin(TAU * 1760.0 * t) + sin(TAU * 2490.0 * t)) * 0.5 * exp(-t * 35.0)
		var thud := sin(TAU * lerpf(180.0, 70.0, t / 0.2) * t) * exp(-t * 18.0)
		samples[i] = 0.45 * snap + 0.5 * thud + 0.15 * rng.randf_range(-1.0, 1.0) * exp(-t * 50.0)
	return _to_wav(samples)


## Low growl rising in pitch: the boss rages (a health phase, the time pressure; P4-A2).
static func rage() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 53
	var samples := _blank(0.45)
	var phase := 0.0
	for i in samples.size():
		var t := float(i) / MIX_RATE
		phase += TAU * lerpf(70.0, 140.0, t / 0.45) / MIX_RATE
		var growl := signf(sin(phase)) * 0.35 + sin(phase * 2.0) * 0.3
		var grit := rng.randf_range(-1.0, 1.0) * 0.2
		samples[i] = (growl + grit) * minf(1.0, t * 30.0) * minf(1.0, (0.45 - t) * 8.0)
	return _to_wav(samples)


## Two quick bright notes: a dodge (P4-A2).
static func dodge() -> AudioStreamWAV:
	var samples := _blank(0.16)
	for i in samples.size():
		var t := float(i) / MIX_RATE
		var freq := 1318.5 if t < 0.07 else 1760.0
		samples[i] = sin(TAU * freq * t) * 0.5 * exp(-fmod(t, 0.07) * 25.0)
	return _to_wav(samples)


## Rising four-note fanfare: the boss is down.
static func victory() -> AudioStreamWAV:
	var samples := _blank(0.3)
	var notes := [523.25, 659.25, 783.99, 1046.5]
	for i in samples.size():
		var t := float(i) / MIX_RATE
		var k := mini(int(t / 0.06), notes.size() - 1)
		var tone := sin(TAU * notes[k] * t) * 0.6 + signf(sin(TAU * notes[k] * t)) * 0.2
		samples[i] = tone * minf(1.0, (0.3 - t) * 10.0)
	return _to_wav(samples)


static func _blank(seconds: float) -> PackedFloat32Array:
	var samples := PackedFloat32Array()
	samples.resize(int(MIX_RATE * seconds))
	return samples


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

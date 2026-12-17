class_name SfxPlayer
extends Node
## Pooled audio players (ARCHITECTURE.md 6). A volley of hundreds of shots plays one gunshot,
## at most every GUNSHOT_INTERVAL; all kills of one frame play one kill sound whose pitch rises
## with how many there were (GAME_DESIGN.md 10).

## Sounds of rare events (P3), one player each. Repeats of one closer than ONE_SHOT_INTERVAL
## are dropped, so a burst of events plays one sound.
enum OneShot { CRATE, SEAL, DULL, WARNING, BOOM, VICTORY, EXPLOSION, SPIKE, RAGE, DODGE }

const POOL_SIZE := 4
const GATE_POOL_SIZE := 2
const GUNSHOT_INTERVAL := 0.07
## A gate that is being shot up grows every few frames; the tick is spaced like the gunshot so it
## is a rattle, not a buzz.
const TICK_INTERVAL := 0.07
const MAX_PITCH_STEPS := 5
## Repeats of one rare sound closer than this are dropped.
const ONE_SHOT_INTERVAL := 0.1

var _gun_players: Array[AudioStreamPlayer] = []
var _kill_players: Array[AudioStreamPlayer] = []
var _good_players: Array[AudioStreamPlayer] = []
var _bad_players: Array[AudioStreamPlayer] = []
var _tick_players: Array[AudioStreamPlayer] = []
var _land_players: Array[AudioStreamPlayer] = []
var _gun_next: int = 0
var _kill_next: int = 0
var _good_next: int = 0
var _bad_next: int = 0
var _tick_next: int = 0
var _land_next: int = 0
var _grew_this_frame: bool = false
var _landed_this_frame: bool = false
var _since_gunshot: float = GUNSHOT_INTERVAL
var _since_tick: float = TICK_INTERVAL
var _kills_this_frame: int = 0
var _shot_this_frame: bool = false
var _one_shots: Array[AudioStreamPlayer] = []
var _since_one_shot := PackedFloat32Array()


func _ready() -> void:
	var gun := SfxBank.gunshot()
	var kill := SfxBank.kill()
	for i in POOL_SIZE:
		_gun_players.append(_make_player(gun, -12.0))
		_kill_players.append(_make_player(kill, -6.0))
	var good := SfxBank.gate_good()
	var bad := SfxBank.gate_bad()
	var tick := SfxBank.gate_tick()
	var land := SfxBank.landing()
	for i in GATE_POOL_SIZE:
		_good_players.append(_make_player(good, -4.0))
		_bad_players.append(_make_player(bad, -4.0))
		_tick_players.append(_make_player(tick, -8.0))
		_land_players.append(_make_player(land, -6.0))
	var streams: Array[AudioStreamWAV] = [
		SfxBank.crate_break(),
		SfxBank.seal_break(),
		SfxBank.dull(),
		SfxBank.warning(),
		SfxBank.boom(),
		SfxBank.victory(),
		SfxBank.explosion(),
		SfxBank.spike(),
		SfxBank.rage(),
		SfxBank.dodge(),
	]
	for stream in streams:
		_one_shots.append(_make_player(stream, -5.0))
	_since_one_shot.resize(streams.size())
	_since_one_shot.fill(ONE_SHOT_INTERVAL)


## Plays a rare event's sound now unless the same one played within ONE_SHOT_INTERVAL.
func play(sound: OneShot) -> void:
	if _since_one_shot[sound] < ONE_SHOT_INTERVAL:
		return
	_since_one_shot[sound] = 0.0
	_one_shots[sound].play()


func shots_fired() -> void:
	_shot_this_frame = true


func enemy_killed() -> void:
	_kills_this_frame += 1


## A passed gate. A multiplier plays higher, as a bigger reward.
func gate_passed(positive: bool, big: bool) -> void:
	if positive:
		_good_players[_good_next].pitch_scale = 1.25 if big else 1.0
		_good_players[_good_next].play()
		_good_next = (_good_next + 1) % GATE_POOL_SIZE
	else:
		_bad_players[_bad_next].play()
		_bad_next = (_bad_next + 1) % GATE_POOL_SIZE


## A growth gate rose a level. Several in one frame play one tick, and ticks are TICK_INTERVAL
## apart however fast the gate grows.
func gate_grew() -> void:
	_grew_this_frame = true


func soldiers_landed() -> void:
	_landed_this_frame = true


## Called once per frame after the frame's events were reported.
func flush(delta: float) -> void:
	_since_gunshot += delta
	_since_tick += delta
	for k in _since_one_shot.size():
		_since_one_shot[k] += delta
	if _shot_this_frame and _since_gunshot >= GUNSHOT_INTERVAL:
		_since_gunshot = 0.0
		var gun := _gun_players[_gun_next]
		_gun_next = (_gun_next + 1) % POOL_SIZE
		gun.pitch_scale = 1.0
		gun.play()
	if _kills_this_frame > 0:
		var player := _kill_players[_kill_next]
		_kill_next = (_kill_next + 1) % POOL_SIZE
		player.pitch_scale = 1.0 + 0.08 * mini(_kills_this_frame - 1, MAX_PITCH_STEPS)
		player.play()
	if _grew_this_frame and _since_tick >= TICK_INTERVAL:
		_since_tick = 0.0
		_tick_players[_tick_next].play()
		_tick_next = (_tick_next + 1) % GATE_POOL_SIZE
	if _landed_this_frame:
		_land_players[_land_next].play()
		_land_next = (_land_next + 1) % GATE_POOL_SIZE
	_shot_this_frame = false
	_kills_this_frame = 0
	_grew_this_frame = false
	_landed_this_frame = false


func _make_player(stream: AudioStream, volume_db: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	add_child(player)
	return player

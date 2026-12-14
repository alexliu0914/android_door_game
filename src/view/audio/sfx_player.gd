class_name SfxPlayer
extends Node
## Pooled audio players (ARCHITECTURE.md 6). A volley of hundreds of shots plays one gunshot,
## at most every GUNSHOT_INTERVAL; all kills of one frame play one kill sound whose pitch rises
## with how many there were (GAME_DESIGN.md 10).

const POOL_SIZE := 4
const GUNSHOT_INTERVAL := 0.07
const MAX_PITCH_STEPS := 5

var _gun_players: Array[AudioStreamPlayer] = []
var _kill_players: Array[AudioStreamPlayer] = []
var _gun_next: int = 0
var _kill_next: int = 0
var _since_gunshot: float = GUNSHOT_INTERVAL
var _kills_this_frame: int = 0
var _shot_this_frame: bool = false


func _ready() -> void:
	var gun := SfxBank.gunshot()
	var kill := SfxBank.kill()
	for i in POOL_SIZE:
		_gun_players.append(_make_player(gun, -12.0))
		_kill_players.append(_make_player(kill, -6.0))


func shots_fired() -> void:
	_shot_this_frame = true


func enemy_killed() -> void:
	_kills_this_frame += 1


## Called once per frame after the frame's events were reported.
func flush(delta: float) -> void:
	_since_gunshot += delta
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
	_shot_this_frame = false
	_kills_this_frame = 0


func _make_player(stream: AudioStream, volume_db: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	add_child(player)
	return player

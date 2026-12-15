class_name BattleCamera
extends Camera3D
## The battle camera (P3-12). At rest it frames a small squad low on the screen, its front row
## about 19% above the bottom edge, and looks far up the lane at a shallow 32 degrees. The resting
## spot is worked out from the screen's aspect, so a taller or squarer phone keeps the squad at
## the same height on screen and the same lane width across. A big
## round formation reaches far behind the squad's front (300 soldiers are about 7.6 m across), so
## the camera eases back along its own view axis just far enough to keep the whole formation on
## screen. Pulling back along the axis keeps the tilt, and shows more of the approaching enemies
## and gates, not less.

## Downward tilt of the view.
const PITCH_DEGREES := 32.0
## Share of the screen height where the squad's front row sits at rest (0 top, 1 bottom).
const SQUAD_SCREEN_Y := 0.81
## Half the width, in metres, the screen spans at the squad's front row at rest. Wide enough that
## a small squad hugging a lane wall (4.5 m out) does not make the camera pull back.
const REST_HALF_WIDTH := 5.8
## Share of the screen height the rearmost soldier may reach (0 top, 1 bottom).
const BOTTOM_LIMIT := 0.93
## Share of the screen half width the widest soldier may reach.
const SIDE_LIMIT := 0.92
## Soldier body radius plus a little air, in metres.
const BODY_PAD := 0.4
## Higher is faster; the pull covers about 63% of its distance in 1 / EASE_RATE seconds.
const EASE_RATE := 3.0
## Shake amplitude decay per second (presentation only, GAME_DESIGN.md 10).
const SHAKE_DECAY := 4.0
const SHAKE_METRES := 0.35

var _rest: Transform3D
var _rest_screen := Vector2.ZERO
var _pull: float = 0.0
var _shake: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 7
	_update_rest(get_viewport().get_visible_rect().size)
	transform = _rest


## The resting transform for a screen of this size: tilted down by PITCH_DEGREES, far enough back
## that REST_HALF_WIDTH spans half the screen width at the squad's front row (z = 0), and placed so
## that row is SQUAD_SCREEN_Y down the screen.
func rest_for(screen: Vector2) -> Transform3D:
	var tans := _tangents(screen)
	var basis := Basis(Vector3.RIGHT, -deg_to_rad(PITCH_DEGREES))
	var depth := REST_HALF_WIDTH / tans.x
	var below := (SQUAD_SCREEN_Y * 2.0 - 1.0) * tans.y
	# The front row lies `depth` ahead along the view axis and `depth * below` under it.
	var origin := basis.z * depth + basis.y * depth * below
	return Transform3D(basis, origin)


## Metres the camera must sit behind its resting spot for a formation reaching back to rear_z
## and out to half_width (both from the squad's front row, ground level) to stay on screen.
func pull_for(rear_z: float, half_width: float, screen: Vector2) -> float:
	if screen.x <= 0.0 or screen.y <= 0.0:
		return 0.0
	var tans := _tangents(screen)
	var local := rest_for(screen).affine_inverse() * Vector3(0.0, 0.0, rear_z + BODY_PAD)
	var depth := -local.z
	var down := (BOTTOM_LIMIT * 2.0 - 1.0) * tans.y
	var need_down := -local.y / down - depth
	var need_side := (half_width + BODY_PAD) / (SIDE_LIMIT * tans.x) - depth
	return maxf(maxf(need_down, need_side), 0.0)


## Eases the camera towards the spot that frames the given formation extent.
func follow(rear_z: float, half_width: float, delta: float) -> void:
	var screen := get_viewport().get_visible_rect().size
	_update_rest(screen)
	var target := pull_for(rear_z, half_width, screen)
	_pull = lerpf(_pull, target, 1.0 - exp(-EASE_RATE * delta))
	var jolt := Vector3.ZERO
	if _shake > 0.0:
		var amp := _shake * _shake * SHAKE_METRES
		jolt = Vector3(_rng.randf_range(-amp, amp), _rng.randf_range(-amp, amp), 0.0)
		_shake = maxf(_shake - SHAKE_DECAY * delta, 0.0)
	transform = _rest.translated_local(Vector3(0.0, 0.0, _pull) + jolt)


## A jolt of strength 0..1 that dies away in about 1 / SHAKE_DECAY seconds.
func shake(strength: float) -> void:
	_shake = maxf(_shake, clampf(strength, 0.0, 1.0))


## Back to the resting spot at once, for a new run.
func reset() -> void:
	_pull = 0.0
	_shake = 0.0
	_update_rest(get_viewport().get_visible_rect().size)
	transform = _rest


func _update_rest(screen: Vector2) -> void:
	if screen == _rest_screen or screen.x <= 0.0 or screen.y <= 0.0:
		return
	_rest_screen = screen
	_rest = rest_for(screen)


## Tangents of the half field of view across (x) and up (y) for a screen of this size.
func _tangents(screen: Vector2) -> Vector2:
	var tan_h := tan(deg_to_rad(fov * 0.5))
	if keep_aspect == KEEP_WIDTH:
		return Vector2(tan_h, tan_h * screen.y / screen.x)
	return Vector2(tan_h * screen.x / screen.y, tan_h)

class_name BattleCamera
extends Camera3D
## The battle camera. At rest it frames a small squad low on the screen. A big formation reaches
## far behind the squad's front (300 soldiers are 20 rows of up to 15), so the camera eases back
## along its own view axis just far enough to keep the whole formation on screen. Pulling back
## along the axis keeps the tilt, and shows more of the approaching enemies and gates, not less.

## Share of the screen height the rearmost soldier may reach (0 top, 1 bottom).
const BOTTOM_LIMIT := 0.9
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
var _pull: float = 0.0
var _shake: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rest = transform
	_rng.seed = 7


## Metres the camera must sit behind its resting spot for a formation reaching back to rear_z
## and out to half_width (both from the squad's front row, ground level) to stay on screen.
func pull_for(rear_z: float, half_width: float, screen: Vector2) -> float:
	if screen.x <= 0.0 or screen.y <= 0.0:
		return 0.0
	var tan_h := tan(deg_to_rad(fov * 0.5))
	var tan_v := tan_h * screen.y / screen.x if keep_aspect == KEEP_WIDTH else tan_h
	if keep_aspect != KEEP_WIDTH:
		tan_h = tan_v * screen.x / screen.y
	var local := _rest.affine_inverse() * Vector3(0.0, 0.0, rear_z + BODY_PAD)
	var depth := -local.z
	var down := (BOTTOM_LIMIT * 2.0 - 1.0) * tan_v
	var need_down := -local.y / down - depth
	var need_side := (half_width + BODY_PAD) / (SIDE_LIMIT * tan_h) - depth
	return maxf(maxf(need_down, need_side), 0.0)


## Eases the camera towards the spot that frames the given formation extent.
func follow(rear_z: float, half_width: float, delta: float) -> void:
	var target := pull_for(rear_z, half_width, get_viewport().get_visible_rect().size)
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
	transform = _rest

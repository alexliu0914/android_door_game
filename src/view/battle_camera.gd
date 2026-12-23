class_name BattleCamera
extends Camera3D
## The battle camera. Where it stands comes from CameraPolicy (P4-A6.1): the closer C4 framing, or
## on a screen too short for it the nearest one that costs the player no time to react. The pitch
## is settled once per screen; as the army grows only the distance follows, eased, so neither the
## picture nor the drag scale jumps. Until configure(), and with set_original(true), it is the
## shipped camera (P3-12): 32 degrees down, a small squad's front row about 19% above the bottom
## edge, easing back along its own view axis just far enough to keep a big army on screen.

## The shipped framing.
const PITCH_DEGREES := CameraFraming.SHIPPED_PITCH
const SQUAD_SCREEN_Y := CameraFraming.SHIPPED_FRONT_Y
const REST_HALF_WIDTH := CameraFraming.SHIPPED_HALF_WIDTH
const BOTTOM_LIMIT := CameraFraming.SHIPPED_BOTTOM
const SIDE_LIMIT := CameraFraming.SHIPPED_SIDE
const BODY_PAD := CameraFraming.SHIPPED_BODY_PAD
## Higher is faster; the camera covers about 63% of its way in 1 / EASE_RATE seconds.
const EASE_RATE := 3.0
## Away from an army that just grew: twice as fast, or its rear row would stay out of sight for as
## long as it takes to grow in.
const EASE_OUT_RATE := 6.0
## Shake amplitude decay per second (presentation only, GAME_DESIGN.md 10).
const SHAKE_DECAY := 4.0
const SHAKE_METRES := 0.35
const ORIGINAL_NAME := "original"

var _framing: CameraFraming
var _policy: CameraPolicy
var _original: bool = false
## What set_screen() was last told: size, then safe top, safe bottom and HUD height.
var _screen := Vector2.ZERO
var _covered := Vector3.ZERO
## The camera stands here, short of a shake; the angle only changes in a jump.
var _at: CameraFraming.Plan
var _snap: bool = false
var _shake: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 7
	reset()


## Tells the camera about the game; from the next set_screen() on it uses the new framings.
func configure(scene_constants: CameraFraming.Scene) -> void:
	keep_aspect = KEEP_WIDTH
	fov = CameraFraming.FOV
	_framing = CameraFraming.new(scene_constants)
	if _screen != Vector2.ZERO:
		_choose()


## The screen in layout pixels, what the camera hole and the gesture bar take of it, and the HUD's
## height below the camera hole. Cheap to call when nothing changed; otherwise it picks the
## framing anew and the next follow() starts on it.
func set_screen(size: Vector2, safe_top: float, safe_bottom: float, hud_height: float) -> void:
	var covered := Vector3(safe_top, safe_bottom, hud_height)
	if size.x <= 0.0 or size.y <= 0.0 or (size == _screen and covered == _covered):
		return
	_screen = size
	_covered = covered
	if _framing != null:
		_choose()


## The shipped camera instead of the chosen framing, for before and after pictures.
func set_original(on: bool) -> void:
	_snap = _snap or on != _original
	_original = on


func framing_name() -> String:
	return ORIGINAL_NAME if _is_shipped() else _policy.name()


## Degrees the chosen framing looks down.
func framing_pitch() -> float:
	return PITCH_DEGREES if _is_shipped() else _policy.pitch


## Eases towards the framing of an army of real_count. `extent` is how far the drawn figures reach
## right now: x from the middle of the lane, wherever the squad stands, z behind the front line.
func follow(real_count: int, extent: Vector2, delta: float) -> void:
	var goal := _goal(real_count, extent)
	if _snap:
		_snap = false
		_at = goal
	var out := goal.distance > _at.distance and not _is_shipped()
	var rate := EASE_OUT_RATE if out else EASE_RATE
	var share := 1.0 - exp(-rate * delta)
	_at.angle = goal.angle
	_at.distance = lerpf(_at.distance, goal.distance, share)
	_at.drop = lerpf(_at.drop, goal.drop, share)
	var jolt := Vector2.ZERO
	if _shake > 0.0:
		var amp := _shake * _shake * SHAKE_METRES
		jolt = Vector2(_rng.randf_range(-amp, amp), _rng.randf_range(-amp, amp))
		_shake = maxf(_shake - SHAKE_DECAY * delta, 0.0)
		if not _is_shipped():
			jolt = _held_back(jolt, real_count, extent)
	transform = _at.transform().translated_local(Vector3(jolt.x, jolt.y, 0.0))


## A jolt of strength 0..1 that dies away in about 1 / SHAKE_DECAY seconds.
func shake(strength: float) -> void:
	_shake = maxf(_shake, clampf(strength, 0.0, 1.0))


## Back to the framing of a single soldier at once, for a new run.
func reset() -> void:
	_shake = 0.0
	_snap = false
	_at = _goal(1, Vector2.ZERO)
	transform = _at.transform()


## The shipped camera's resting transform for a screen of this size.
func rest_for(screen: Vector2) -> Transform3D:
	return CameraFraming.shipped_for(_tangents(screen), Vector2.ZERO).transform()


## Metres the shipped camera sits behind its resting spot for a formation reaching back to rear_z
## and out to half_width.
func pull_for(rear_z: float, half_width: float, screen: Vector2) -> float:
	if screen.x <= 0.0 or screen.y <= 0.0:
		return 0.0
	var tans := _tangents(screen)
	var pulled := CameraFraming.shipped_for(tans, Vector2(half_width, rear_z))
	return pulled.distance - CameraFraming.shipped_for(tans, Vector2.ZERO).distance


func _choose() -> void:
	_framing.set_screen(_screen, _covered.x, _covered.y, _covered.z)
	_policy = CameraPolicy.new(_framing)
	_snap = true


func _is_shipped() -> bool:
	return _original or _policy == null or _policy.kind == CameraPolicy.Kind.SHIPPED


func _goal(real_count: int, extent: Vector2) -> CameraFraming.Plan:
	if _is_shipped():
		var screen := _screen
		if screen == Vector2.ZERO:
			screen = get_viewport().get_visible_rect().size
		return CameraFraming.shipped_for(_tangents(screen), extent)
	return _framing.widened(_policy.plan(real_count), real_count, extent)


## C4 leaves little air around the army, so a jolt goes no further than the army and the edges of
## the lane stay in the picture. Down it is free: CameraPolicy allows for that one.
func _held_back(jolt: Vector2, real_count: int, extent: Vector2) -> Vector2:
	var room := _framing.room(_at, real_count, extent)
	return Vector2(clampf(jolt.x, -room.x, room.x), minf(jolt.y, room.y))


## Tangents of the half field of view across (x) and up (y) for a screen of this size.
func _tangents(screen: Vector2) -> Vector2:
	var tan_h := tan(deg_to_rad(fov * 0.5))
	if keep_aspect == KEEP_WIDTH:
		return Vector2(tan_h, tan_h * screen.y / screen.x)
	return Vector2(tan_h * screen.x / screen.y, tan_h)

class_name SquadAim
extends RefCounted
## Which way each drawn soldier's body faces in the boss fight (P4-A3, ARCHITECTURE.md 4.16). The
## sim turns every volley towards the boss when it is fired (BossAim) and stores nothing about it,
## so the view works the same direction out from the same rule, for the places of the figures.
## Bodies aim at a point that follows the boss smoothly, not the boss itself, so a strafing or
## leaping boss does not make the army twitch; turning in at the fight's start and back after the
## boss dies (or the run restarts) is eased the same way. Presentation only.

## 1/s: how quickly the followed point catches up with the boss.
const FOLLOW := 10.0
## 1/s: how quickly the bodies turn in when aiming starts and back to straight when it ends.
const BLEND := 5.0

var drifts := PackedFloat32Array()
var _x: float = 0.0
var _z: float = 0.0
var _limit: float = 0.0
var _weight: float = 0.0
var _tracking := false


func reset() -> void:
	_weight = 0.0
	_tracking = false
	drifts.clear()


## This frame's facing (a drift, 0 straight ahead) of the first n figures, which stand at (xs, zs),
## or empty when nobody turns.
func update(
	world: SimWorld, delta: float, n: int, xs: PackedFloat32Array, zs: PackedFloat32Array
) -> PackedFloat32Array:
	var limit := world.boss_aim_limit
	var boss := world.boss
	if limit > 0.0:
		if not _tracking:
			_x = boss.x
			_z = boss.z
			_tracking = true
		var k := 1.0 - exp(-FOLLOW * delta)
		_x = lerpf(_x, boss.x, k)
		_z = lerpf(_z, boss.z, k)
		_limit = limit
	_weight = move_toward(_weight, 1.0 if limit > 0.0 else 0.0, BLEND * delta)
	if _weight <= 0.0:
		_tracking = false
		drifts.clear()
		return drifts
	drifts.resize(n)
	for i in n:
		drifts[i] = BossAim.drift(xs[i], zs[i], _x, _z, _limit) * _weight
	return drifts

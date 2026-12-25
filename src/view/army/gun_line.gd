class_name GunLine
extends RefCounted
## Lets bullets leave the drawn guns (P4-A6.1). The sim starts a bullet at the feet of a real
## soldier, but only every other soldier is drawn, so drawn as they are most bullets would rise out
## of bare ground between or beside the figures. The line runs along the muzzles of the foremost
## figures, column by column across the lane. Behind it a bullet is hidden in the army; from the
## line on it is drawn at gun height, sinks to its flight height and, over the first metre and a
## half, comes over from the nearest gun to its true path. Hits, damage and the path itself stay
## the sim's; past JOIN metres the drawn bullet is exactly where the real one is.

const COLUMN := 0.5
## Metres ahead of the line over which a bullet appears, joins its path, and sinks.
const APPEAR := 0.4
const JOIN := 1.5
const SINK := 5.0
## Furthest a bullet is drawn aside from its true path.
const MOST_ASIDE := 0.35

var _half: float
var _columns: int
var _z := PackedFloat32Array()
var _x := PackedFloat32Array()
var _height: float = 0.4
var _standing: bool = false


func _init(half_lane: float) -> void:
	_half = half_lane
	_columns = ceili(half_lane * 2.0 / COLUMN)
	_z.resize(_columns)
	_x.resize(_columns)


## Lays the line along this frame's figures; `muzzle` is the gun's mouth relative to their feet.
func follow(frame: ArmyFrame, muzzle: Vector3) -> void:
	_z.fill(INF)
	_height = muzzle.y
	_standing = frame.standing > 0
	for i in frame.standing:
		var column := clampi(floori((frame.x[i] + _half) / COLUMN), 0, _columns - 1)
		var z := frame.z[i] + muzzle.z
		if z < _z[column]:
			_z[column] = z
			_x[column] = frame.x[i] + muzzle.x
	_fill_gaps()


## Where bullets in the column at `x` come into sight.
func line_at(x: float) -> float:
	return _z[clampi(floori((x + _half) / COLUMN), 0, _columns - 1)]


## Moves the bullet whose transform starts at buf[o] onto the line's rule.
func place(buf: PackedFloat32Array, o: int, flight_height: float) -> void:
	if not _standing:
		return
	var x := buf[o + 3]
	var column := clampi(floori((x + _half) / COLUMN), 0, _columns - 1)
	var ahead := _z[column] - buf[o + 11]
	if ahead >= SINK:
		return
	buf[o + 7] = lerpf(_height, flight_height, clampf(ahead / SINK, 0.0, 1.0))
	if ahead >= JOIN:
		return
	var aside := _x[column] - x
	if absf(aside) <= MOST_ASIDE:
		buf[o + 3] = x + aside * (1.0 - maxf(ahead, 0.0) / JOIN)
	var size := clampf(ahead / APPEAR, 0.0, 1.0)
	if size < 1.0:
		for k: int in [0, 2, 5, 8, 10]:
			buf[o + k] *= size


## A column without a figure takes the line of the nearest one that has.
func _fill_gaps() -> void:
	if not _standing:
		return
	var last := -1
	for k in _columns:
		if _z[k] == INF:
			continue
		for gap in range(last + 1, k):
			var from := k if last < 0 or k - gap < gap - last else last
			_z[gap] = _z[from]
			_x[gap] = _x[from]
		last = k
	for gap in range(last + 1, _columns):
		_z[gap] = _z[last]
		_x[gap] = _x[last]

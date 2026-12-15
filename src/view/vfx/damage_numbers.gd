class_name DamageNumbers
extends Node3D
## Floating damage numbers (P3-6, GAME_DESIGN.md 10): a fixed pool of Label3D nodes created once,
## so combat never instantiates or frees anything. 300 soldiers land hundreds of hits a frame, so
## hits are first summed per frame into buckets of COLUMN_WIDTH x BAND_DEPTH metres; each bucket
## then adds to a young number floating within MERGE_DISTANCE (the same target, a moment ago) or
## takes a free label. At most MAX_SHOWN numbers float at once and at most NEW_PER_FRAME start
## per frame; the rest are dropped. Hits far above the recent typical number are gold and larger.
## Digits only: Label3D has no CJK font in CI.

const MAX_SHOWN := 24
const NEW_PER_FRAME := 6
const LIFE := 0.7
## A bucket's hits join a number younger than this that started within MERGE_DISTANCE (x, z).
const MERGE_SECONDS := 0.3
const MERGE_DISTANCE := Vector2(1.2, 2.0)
const COLUMN_WIDTH := 1.5
const BAND_DEPTH := 3.0
## Buckets cover COLUMNS x COLUMN_WIDTH metres from X_MIN and BANDS x BAND_DEPTH from Z_MIN;
## hits outside are clamped to the edge buckets.
const X_MIN := -9.0
const COLUMNS := 12
const Z_MIN := -48.0
const BANDS := 18
## A number at least this many times the recent typical one is a big hit.
const BIG_RATIO := 3.0
## Weight of each new number in the running typical value.
const TYPICAL_RATE := 0.1
const RISE := 1.2
const START_Y := 1.6
const NORMAL_COLOR := Color(1.0, 1.0, 1.0)
const BIG_COLOR := Color(1.0, 0.8, 0.2)
const NORMAL_PIXEL := 0.0055
const BIG_PIXEL := 0.009
## Age of a free label. Not LIFE itself: float32 storage makes 0.7 a hair below the constant.
const SPENT := 1.0e9

var enabled: bool = true:
	set(value):
		enabled = value
		if not enabled:
			clear()

var _labels: Array[Label3D] = []
var _age := PackedFloat32Array()
var _value := PackedFloat32Array()
# Where each number started, kept here so merging does not query the nodes.
var _px := PackedFloat32Array()
var _pz := PackedFloat32Array()
var _pending := PackedFloat32Array()
var _young := PackedInt32Array()
var _young_count: int = 0
var _sum := PackedFloat32Array()
var _sum_x := PackedFloat32Array()
var _sum_z := PackedFloat32Array()
var _hits := PackedInt32Array()
var _touched := PackedInt32Array()
var _touched_count: int = 0
## Typical damage of one hit lately, the bar a hit must clear threefold to be gold.
var _typical: float = 0.0
## Heaviest single hit per bucket this frame.
var _max := PackedFloat32Array()
## Whether each number has taken a big hit; it stays gold while it floats.
var _big := PackedByteArray()


func _ready() -> void:
	for i in MAX_SHOWN:
		var label := Label3D.new()
		label.font_size = 64
		label.outline_size = 12
		label.outline_modulate = Color(0, 0, 0, 0.9)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.shaded = false
		label.render_priority = 4
		label.outline_render_priority = 3
		label.visible = false
		add_child(label)
		_labels.append(label)
	_age.resize(MAX_SHOWN)
	_age.fill(SPENT)
	_value.resize(MAX_SHOWN)
	_px.resize(MAX_SHOWN)
	_pz.resize(MAX_SHOWN)
	_pending.resize(MAX_SHOWN)
	_young.resize(MAX_SHOWN)
	_big.resize(MAX_SHOWN)
	var buckets := COLUMNS * BANDS
	for array: Variant in [_sum, _sum_x, _sum_z, _hits, _touched, _max]:
		array.resize(buckets)


## A hit of `damage` at (x, z); shown at the next flush. O(1), so every hit can be reported.
func add_hit(x: float, z: float, damage: float) -> void:
	if not enabled or damage <= 0.0:
		return
	var col := clampi(floori((x - X_MIN) / COLUMN_WIDTH), 0, COLUMNS - 1)
	var band := clampi(floori((z - Z_MIN) / BAND_DEPTH), 0, BANDS - 1)
	var b := band * COLUMNS + col
	if _hits[b] == 0:
		_touched[_touched_count] = b
		_touched_count += 1
	_hits[b] += 1
	_sum[b] += damage
	_max[b] = maxf(_max[b], damage)
	_sum_x[b] += x
	_sum_z[b] += z


## Turns this frame's hits into numbers, then floats and fades every number. Once per frame.
## Merging only searches the young numbers, and each label's text changes at most once.
func flush(delta: float) -> void:
	_young_count = 0
	for i in MAX_SHOWN:
		if _age[i] < MERGE_SECONDS:
			_young[_young_count] = i
			_young_count += 1
	var started := 0
	for k in _touched_count:
		var b := _touched[k]
		var n := float(_hits[b])
		var ax := _sum_x[b] / n
		var az := _sum_z[b] / n
		var slot := _merge_target(ax, az)
		if slot < 0 and started < NEW_PER_FRAME:
			slot = _free_slot()
			# A full pool stays full for the rest of this frame.
			started = started + 1 if slot >= 0 else NEW_PER_FRAME
			if slot >= 0:
				_start(slot, ax, az)
		if slot >= 0:
			_pending[slot] += _sum[b]
			_judge(slot, _max[b], _sum[b] / n)
		_hits[b] = 0
		_max[b] = 0.0
		_sum[b] = 0.0
		_sum_x[b] = 0.0
		_sum_z[b] = 0.0
	_touched_count = 0
	for i in MAX_SHOWN:
		if _pending[i] > 0.0:
			_show_value(i, _value[i] + _pending[i])
			_pending[i] = 0.0
	_advance(delta)


## Numbers floating right now.
func shown_count() -> int:
	var n := 0
	for label in _labels:
		if label.visible:
			n += 1
	return n


func clear() -> void:
	_touched_count = 0
	_hits.fill(0)
	_sum.fill(0.0)
	_sum_x.fill(0.0)
	_sum_z.fill(0.0)
	_max.fill(0.0)
	_big.fill(0)
	_typical = 0.0
	_age.fill(SPENT)
	_pending.fill(0.0)
	for label in _labels:
		label.visible = false


func _merge_target(x: float, z: float) -> int:
	for k in _young_count:
		var i := _young[k]
		if absf(_px[i] - x) <= MERGE_DISTANCE.x and absf(_pz[i] - z) <= MERGE_DISTANCE.y:
			return i
	return -1


func _free_slot() -> int:
	for i in MAX_SHOWN:
		if _age[i] >= LIFE:
			return i
	return -1


func _start(i: int, x: float, z: float) -> void:
	_age[i] = 0.0
	_value[i] = 0.0
	_big[i] = 0
	_px[i] = x
	_pz[i] = z
	_young[_young_count] = i
	_young_count += 1
	_labels[i].position = Vector3(x, START_Y, z)
	_labels[i].visible = true


## Single hits, not the merged total, decide gold: a pile of ordinary hits is not a big hit, and
## the bar follows the typical single hit, so a long fight does not raise it out of reach.
func _judge(i: int, heaviest: float, mean: float) -> void:
	if _typical <= 0.0:
		_typical = mean
	if heaviest >= BIG_RATIO * _typical:
		_big[i] = 1
	_typical = lerpf(_typical, mean, TYPICAL_RATE)


func _show_value(i: int, value: float) -> void:
	_value[i] = value
	var big := _big[i] == 1
	var label := _labels[i]
	label.text = str(maxi(roundi(value), 1))
	label.modulate = BIG_COLOR if big else NORMAL_COLOR
	label.pixel_size = BIG_PIXEL if big else NORMAL_PIXEL


func _advance(delta: float) -> void:
	for i in MAX_SHOWN:
		if _age[i] >= LIFE:
			continue
		_age[i] += delta
		var label := _labels[i]
		if _age[i] >= LIFE:
			label.visible = false
			_age[i] = SPENT
			continue
		var t := _age[i] / LIFE
		label.position.y = START_Y + RISE * t
		label.modulate.a = 1.0 - t * t
		label.outline_modulate.a = 0.9 * (1.0 - t * t)

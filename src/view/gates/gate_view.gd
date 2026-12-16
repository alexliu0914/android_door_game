class_name GateView
extends Node3D
## Draws the gates of a SimWorld (ARCHITECTURE.md 4.9) with a fixed pool of GateSlot nodes, one
## per possible gate (GateStore.CAPACITY), so a battle never instantiates or frees anything.
## Also remembers where the gates stood a frame ago: a gate that is passed is already gone from
## the world when its GATE_PASSED event arrives, and the shatter effect needs its width.

var _slots: Array[GateSlot] = []
var _seen_min := PackedFloat32Array()
var _seen_max := PackedFloat32Array()
var _seen_effect := PackedInt32Array()


func _ready() -> void:
	for i in GateStore.CAPACITY:
		var slot := GateSlot.new()
		add_child(slot)
		_slots.append(slot)


func render(w: SimWorld, alpha: float) -> void:
	var n := mini(w.gate_count, _slots.size())
	var rows := w.gate_row
	var x_min := w.gate_x_min
	var x_max := w.gate_x_max
	var z := w.gate_z
	var prev_z := w.gate_prev_z
	var kinds := w.gate_effect
	var values := w.gate_value
	var growth := w.gate_is_growth
	var progress := w.gate_progress
	var units := w.gate_unit
	var seal_hp := w.gate_seal_hp
	var seal_max := w.gate_seal_max
	var gains := w.gate_gain
	var max_gains := w.gate_max_gain
	var compare := w.gate_compare_gain
	var capped := w.soldier_total > SoldierStore.CAPACITY
	for i in n:
		var seal := seal_hp[i] / seal_max[i] if seal_hp[i] > 0.0 and seal_max[i] > 0.0 else -1.0
		var slot := _slots[i]
		slot.unit_label = w.unit_label(units[i]) if units[i] >= 0 else ""
		slot.gain = gains[i]
		slot.max_gain = max_gains[i]
		slot.capped = capped
		slot.beats_safe = growth[i] and not is_nan(compare[i]) and gains[i] > compare[i]
		_slots[i].show_gate(
			rows[i],
			kinds[i],
			values[i],
			growth[i],
			Vector2(x_min[i], x_max[i]),
			lerpf(prev_z[i], z[i], alpha),
			progress[i],
			seal
		)
	for i in range(n, _slots.size()):
		_slots[i].visible = false


func tick(delta: float) -> void:
	for slot in _slots:
		slot.tick(delta)


## Call after a frame's events were handled: the gates of this moment are what the next frame's
## GATE_PASSED events (which come after the gate left the world) are looked up in.
func remember(w: SimWorld) -> void:
	_seen_min = w.gate_x_min
	_seen_max = w.gate_x_max
	_seen_effect = w.gate_effect


## Bumps the gate that grew at (x, z): the one centred on x that stands nearest to z.
func pop_gate_at(x: float, z: float) -> void:
	var best: GateSlot = null
	var best_dz := 1.0
	for slot in _slots:
		if not slot.visible:
			continue
		var dz := absf(slot.position.z - z)
		if absf(slot.position.x - x) < 0.01 and dz < best_dz:
			best = slot
			best_dz = dz
	if best != null:
		best.pop()


## Left and right edge of the gate that was passed at centre x, as seen last frame. Falls back
## to a default width when it is unknown.
func span_of_passed(x: float, effect: int) -> Vector2:
	for i in _seen_min.size():
		if _seen_effect[i] == effect and absf((_seen_min[i] + _seen_max[i]) * 0.5 - x) < 0.01:
			return Vector2(_seen_min[i], _seen_max[i])
	return Vector2(x - 1.5, x + 1.5)

class_name HazardView
extends Node3D
## Draws the spike traps of a SimWorld (P3-16) with a fixed pool of HazardSlot nodes, one per
## possible trap (HazardStore.CAPACITY), so a battle never instantiates or frees anything. z is
## interpolated between the last two sim steps.

var _slots: Array[HazardSlot] = []


func _ready() -> void:
	for i in HazardStore.CAPACITY:
		var slot := HazardSlot.new()
		add_child(slot)
		_slots.append(slot)


func render(w: SimWorld, alpha: float) -> void:
	var h := w.hazards
	var n := mini(h.count, _slots.size())
	if n > 0:
		var x0 := h.x_min
		var x1 := h.x_max
		var zs := h.z
		var prev := h.prev_z
		var active := h.active
		var depth := h.depth
		for i in n:
			_slots[i].show_hazard(x0[i], x1[i], lerpf(prev[i], zs[i], alpha), depth, active[i])
	for i in range(n, _slots.size()):
		_slots[i].visible = false


func slot(i: int) -> HazardSlot:
	return _slots[i]


## Traps shown right now.
func visible_count() -> int:
	var n := 0
	for s in _slots:
		if s.visible:
			n += 1
	return n

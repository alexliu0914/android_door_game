class_name CrateView
extends Node3D
## Draws the supply crates of a SimWorld with a fixed pool of CrateSlot nodes, one per possible
## crate (CrateStore.CAPACITY), so a battle never instantiates or frees anything. z is
## interpolated between the last two sim steps.

var _slots: Array[CrateSlot] = []


func _ready() -> void:
	for i in CrateStore.CAPACITY:
		var slot := CrateSlot.new()
		add_child(slot)
		_slots.append(slot)


func render(w: SimWorld, alpha: float) -> void:
	var c := w.crates
	var n := mini(c.count, _slots.size())
	if n > 0:
		var xs := c.x
		var zs := c.z
		var prev := c.prev_z
		var hp := c.hp
		var max_hp := c.max_hp
		var reward := c.reward
		var amount := c.amount
		var half := c.half_width
		var depth := c.depth
		for i in n:
			var f := hp[i] / max_hp[i] if max_hp[i] > 0.0 else 0.0
			var size := Vector2(half[i] * 2.0, depth)
			_slots[i].show_crate(xs[i], lerpf(prev[i], zs[i], alpha), size, f, reward[i], amount[i])
	for i in range(n, _slots.size()):
		_slots[i].visible = false


## Crates shown right now.
func visible_count() -> int:
	var n := 0
	for slot in _slots:
		if slot.visible:
			n += 1
	return n

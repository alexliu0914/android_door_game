class_name BossSim
extends RefCounted
## Step 4: the boss (ARCHITECTURE.md 4.10). Filled in by P3-3; P3-9 only needs it as a bullet eater.


## Whether the boss is on the field and can be hit.
static func is_target(s: SimState) -> bool:
	return s.boss_active and s.boss_hp > 0.0


static func damage(s: SimState, amount: float, x: float, z: float) -> void:
	s.boss_hp = maxf(s.boss_hp - amount, 0.0)
	s.events.push(SimEventBuffer.Kind.OBJECT_HIT, x, z, amount, -1)

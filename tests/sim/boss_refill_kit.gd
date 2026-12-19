class_name BossRefillKit
extends RefCounted
## Boss fights with an exact army for the P4-A5 tests (ARCHITECTURE.md 4.18). Soldiers deal no
## damage and take none (invincible input), so only the test decides who falls and when.

const WAIT_STEPS := 120
## 15 soldiers a second at 60 steps a second.
const STEPS_PER_REFILL := 4


static func fight(field: int, reserve: int, overrides: Dictionary = {}) -> SimWorld:
	var o := {"units.units.0.damage": 0}
	o.merge(overrides, true)
	var w := SimTestKit.world(o)
	var input := safe()
	input.skip_to_boss = true
	input.army_field = field
	input.army_reserve = reserve
	w.step(input)
	SimTestKit.drain(w)
	return w


static func safe() -> SimInput:
	var input := SimInput.new()
	input.invincible = true
	input.boss_hold = true
	return input


static func run(w: SimWorld, steps: int) -> void:
	SimTestKit.run(w, steps, safe())


## Fells n soldiers; the next step removes them.
static func kill(w: SimWorld, n: int) -> void:
	var so := SimTestKit.state(w).soldiers
	for i in mini(n, so.count):
		so.hp[i] = 0.0
	run(w, 1)


static func wipe(w: SimWorld) -> void:
	kill(w, w.soldier_count)

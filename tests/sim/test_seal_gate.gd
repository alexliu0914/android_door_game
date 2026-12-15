extends GutTest
## Sealed gates (P3-8, D20, ARCHITECTURE.md 4.10): a gate with hit points eats bullets until it
## breaks; only a broken seal gives its effect when passed, an unbroken one gives nothing.

const COUNT := GateEffect.Kind.COUNT
const MULT := GateEffect.Kind.MULTIPLY


## Test rifle: 10 damage, 2 shots a second, range 10 m. The gate stands 4 m ahead.
func _sealed(seal_hp: float, z: float = -4.0, value: float = 5.0) -> SimWorld:
	var w := SimTestKit.world()
	var i := SimTestKit.put_gate(w, COUNT, value, z)
	var g := SimTestKit.state(w).gates
	g.seal_hp[i] = seal_hp
	g.seal_max[i] = seal_hp
	return w


func test_a_sealed_gate_eats_bullets_and_loses_hit_points() -> void:
	var w := _sealed(1000.0)
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	var eaten := w.shots_fired - w.projectile_count
	assert_gt(eaten, 0)
	assert_almost_eq(w.gate_seal_hp[0], 1000.0 - 10.0 * eaten, 1e-3)
	assert_eq(w.gate_seal_max[0], 1000.0)


func test_hits_on_a_seal_are_reported_as_object_hits() -> void:
	var w := _sealed(1000.0)
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	var ev := SimTestKit.drain(w)
	assert_gt(ev.count_of(SimEventBuffer.Kind.OBJECT_HIT), 0)
	assert_eq(ev.count_of(SimEventBuffer.Kind.ENEMY_HIT), 0)


func test_a_seal_breaks_at_zero_and_then_lets_bullets_through() -> void:
	var w := _sealed(25.0)
	var steps := SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.gate_seal_hp[0] <= 0.0)
	assert_gt(steps, 0)
	var ev := SimTestKit.drain(w)
	assert_eq(ev.count_of(SimEventBuffer.Kind.SEAL_BROKEN), 1)
	var shots_before := w.shots_fired
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	assert_gt(w.shots_fired, shots_before)
	assert_eq(w.gate_seal_hp[0], 0.0, "a broken seal takes no more damage")


func test_passing_an_unbroken_seal_gives_nothing() -> void:
	var w := _sealed(1000.0, 0.0)
	w.step(SimTestKit.input())
	var ev := SimTestKit.drain(w)
	assert_eq(w.soldier_total, 1, "no soldiers added")
	assert_eq(w.gate_count, 0, "the row is gone")
	assert_eq(ev.count_of(SimEventBuffer.Kind.GATE_SEALED_PASSED), 1)
	assert_eq(ev.count_of(SimEventBuffer.Kind.GATE_PASSED), 0)


func test_passing_a_broken_seal_gives_its_effect() -> void:
	var w := _sealed(0.0, 0.0)
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 6)


func test_a_template_seals_its_gate_with_seal_seconds_of_fire() -> void:
	# 60 rifles (1200 power): a sealed x3 multiplier with 2 s of fire, 2400 hit points.
	var templates := [
		{"weight": 1, "gates": [{"effect": "multiply", "start": 3.0, "seal_seconds": 2.0}]}
	]
	var w := SimTestKit.world({"gates.templates": templates}, RunConfig.Mode.BATTLE, 4, 59)
	var st := SimTestKit.state(w)
	GateRowSim.spawn_row(st)
	assert_eq(st.gates.effect[0], MULT)
	assert_almost_eq(st.gates.value(0), 3.0, 1e-5)
	assert_almost_eq(st.gates.seal_hp[0], 2400.0, 1e-3)
	assert_eq(st.gates.seal_max[0], st.gates.seal_hp[0])
	assert_false(st.gates.is_growth(0), "a sealed gate does not grow")

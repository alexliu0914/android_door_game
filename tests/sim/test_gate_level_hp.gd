extends GutTest
## Damage a growth gate needs (P4-A1.5, ARCHITECTURE.md 4.14): its full durability is the level's
## expected fire power when it arrives x the shooting window x hit_rate x fill_share x
## durability_scale, and the player's own fire never enters, so a stronger army fills it faster.
## Test data: hit_rate 0.5, fill_share 1, scale 1; spawn line z -30; rifle range below.

const GROWTH := [{"weight": 1, "gates": [{"effect": "count", "start": -1.5, "top": 2.5}]}]
## Expected power 100 at 0 s rising to 1000 at 10 s; the world scrolls at 5 m/s.
const CURVE := [{"at": 0, "power": 100}, {"at": 10, "power": 1000}]


func _world(soldiers: int, extra: Dictionary = {}) -> SimWorld:
	var o := {
		"gates.templates": GROWTH,
		"levels.levels.0.growth_power": CURVE,
		"battle.arena.scroll_speed": 5.0,
	}
	o.merge(extra, true)
	return SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, soldiers - 1)


## The lone growth gate's whole durability: (levels - 1) x level_hp.
func _durability(w: SimWorld) -> float:
	var st := SimTestKit.state(w)
	GateRowSim.spawn_row(st)
	var i := st.gates.count - 1
	return (st.gates.levels[i] - 1) * st.gates.level_hp[i]


func test_durability_is_expected_power_at_arrival_times_the_window_and_hit_rate() -> void:
	var w := _world(20)
	var st := SimTestKit.state(w)
	var range_m: float = st.unit_range[st.battle.squad_unit]
	var window := minf(range_m, 30.0) / 5.0
	# The row arrives 30 m / 5 m/s = 6 s after it spawns at level time 0.
	var power := 100.0 * pow(10.0, 0.6)
	assert_almost_eq(_durability(w), power * window * 0.5, 1e-2)


func test_the_players_army_does_not_change_the_durability() -> void:
	var small := _durability(_world(10))
	var big := _durability(_world(150))
	assert_almost_eq(big, small, 1e-2, "army size")
	var strong := _world(10)
	var st := SimTestKit.state(strong)
	st.weapon_tier = st.battle.weapon_damage.size() - 1
	st.atk_bonus = 2.0
	assert_almost_eq(_durability(strong), small, 1e-2, "weapon tier and bonuses")


func test_later_rows_cost_what_the_curve_says_later() -> void:
	var w := _world(20)
	var early := _durability(w)
	SimTestKit.state(w).level_time = 4.0
	var later := _durability(w)
	# Arrival at 10 s instead of 6 s: the curve's power 1000 instead of 100 x 10^0.6.
	assert_almost_eq(later / early, 1000.0 / (100.0 * pow(10.0, 0.6)), 1e-3)


func test_scale_and_fill_share_multiply_the_durability() -> void:
	var base := _durability(_world(20))
	var w := _world(20, {"gates.growth.durability_scale": 2.0, "gates.growth.fill_share": 0.5})
	assert_almost_eq(_durability(w), base, 1e-2)
	w = _world(20, {"gates.growth.hit_rate": 1.0})
	assert_almost_eq(_durability(w), base * 2.0, 1e-2)


func test_the_curve_is_log_linear_between_points_and_flat_beyond() -> void:
	var level := SimTestKit.registry({"levels.levels.0.growth_power": CURVE}).levels[0]
	assert_almost_eq(level.growth_power(5.0), 100.0 * sqrt(10.0), 1e-2, "geometric midpoint")
	assert_almost_eq(level.growth_power(-1.0), 100.0, 1e-4)
	assert_almost_eq(level.growth_power(99.0), 1000.0, 1e-3)


func test_a_plain_gate_has_no_level_hp() -> void:
	var w := _world(
		10, {"gates.templates": [{"weight": 1, "gates": [{"effect": "count", "start": 1.0}]}]}
	)
	var st := SimTestKit.state(w)
	GateRowSim.spawn_row(st)
	assert_eq(st.gates.levels[0], 1)
	assert_eq(st.gates.level_hp[0], 0.0)

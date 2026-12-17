extends GutTest
## Boss-fight aim (P4-A3, D28, ARCHITECTURE.md 4.16): while the boss can be hit, each soldier turns
## its shot towards the boss's ground position at the moment it fires, at most boss_aim.max_deg off
## straight ahead, never backwards; a boss beside or behind the soldier leaves the shot straight.
## A shotgun's fan keeps its spread around the aimed direction. Test boss: 2 x 1 m.

const RIFLE := 0
const SCATTER := 3


func _state(max_deg: float, threshold: int = 3) -> SimState:
	var o := {"battle.boss_aim.max_deg": max_deg, "battle.volley.merge_threshold": threshold}
	var s := SimState.new(RunConfig.new(1), SimTestKit.registry(o))
	s.enemy_grid.rebuild(s.enemies.pos_x, s.enemies.pos_z, s.enemies.count)
	return s


func _put_boss(s: SimState, x: float, z: float) -> void:
	s.boss_active = true
	s.boss_hp = 1000.0
	s.boss_max_hp = 1000.0
	s.boss_x = x
	s.boss_z = z


func _drifts(s: SimState) -> Array:
	var out := []
	for i in s.projectiles.count:
		out.append(s.projectiles.drift[i])
	out.sort()
	return out


func test_the_aim_points_at_the_boss_within_the_limit() -> void:
	var limit := tan(deg_to_rad(20.0))
	assert_almost_eq(BossAim.drift(-3.0, 0.0, 0.0, -10.0, limit), 0.3, 1e-6, "3 m over 10 m")
	assert_almost_eq(BossAim.drift(3.0, 0.0, 0.0, -10.0, limit), -0.3, 1e-6, "mirrored")
	assert_almost_eq(BossAim.drift(-8.0, 0.0, 0.0, -10.0, limit), limit, 1e-6, "capped")
	assert_almost_eq(BossAim.drift(8.0, 0.0, 0.0, -10.0, limit), -limit, 1e-6, "capped")
	assert_eq(BossAim.drift(-3.0, 0.0, 0.0, -10.0, 0.0), 0.0, "0 degrees keeps it straight")


func test_a_boss_beside_behind_or_on_top_leaves_the_shot_straight() -> void:
	var limit := tan(deg_to_rad(30.0))
	assert_eq(BossAim.drift(-3.0, -10.0, 0.0, -10.0, limit), 0.0, "exactly beside")
	assert_eq(BossAim.drift(-3.0, -10.0, 0.0, -9.0, limit), 0.0, "behind")
	assert_eq(BossAim.drift(0.0, -10.0, 0.0, -10.0, limit), 0.0, "on top")
	var near := BossAim.drift(-3.0, -10.0, 0.0, -10.0 - 1e-4, limit)
	assert_true(absf(near) <= limit, "a hair ahead stays within the limit")
	var tiny := BossAim.drift(-1e-4, -10.0, 0.0, -10.0 - 1e-4, limit)
	assert_false(is_nan(tiny) or is_inf(tiny), "no division blow-up near zero")


func test_soldiers_aim_only_while_the_boss_can_be_hit() -> void:
	var s := _state(20.0)
	s.soldiers.add(RIFLE, -3.0, 0.0, -3.0, 0.0, 100.0)
	WeaponSim.run(s)
	assert_eq(_drifts(s), [0.0], "no boss: straight")
	s.projectiles.count = 0
	s.soldiers.fire_timer[0] = 0.0
	_put_boss(s, 0.0, -10.0)
	WeaponSim.run(s)
	assert_almost_eq(float(_drifts(s)[0]), 0.3, 1e-6, "boss fight: towards the boss")
	s.projectiles.count = 0
	s.soldiers.fire_timer[0] = 0.0
	s.boss_hp = 0.0
	WeaponSim.run(s)
	assert_eq(_drifts(s), [0.0], "dead boss: straight again")


func test_zero_degrees_is_the_old_straight_fire() -> void:
	var s := _state(0.0)
	s.soldiers.add(RIFLE, -3.0, 0.0, -3.0, 0.0, 100.0)
	_put_boss(s, 0.0, -10.0)
	WeaponSim.run(s)
	assert_eq(_drifts(s), [0.0])


func test_the_shot_event_carries_the_aim() -> void:
	var s := _state(20.0)
	s.soldiers.add(RIFLE, -3.0, 0.0, -3.0, 0.0, 100.0)
	_put_boss(s, 0.0, -10.0)
	WeaponSim.run(s)
	var i := s.events.kind.find(SimEventBuffer.Kind.SHOT_FIRED)
	assert_almost_eq(s.events.value[i], 0.3, 1e-6)


func test_a_shotgun_fan_is_centred_on_the_aim() -> void:
	var s := _state(20.0)
	s.soldiers.add(SCATTER, -3.0, 0.0, -3.0, 0.0, 150.0)
	_put_boss(s, 0.0, -10.0)
	WeaponSim.run(s)
	var aim := atan(0.3)
	var drifts := _drifts(s)
	assert_eq(drifts.size(), 5)
	var k := 0
	for deg: float in [-15.0, -7.5, 0.0, 7.5, 15.0]:
		assert_almost_eq(float(drifts[k]), tan(aim + deg_to_rad(deg)), 1e-5)
		k += 1


func test_shots_never_fly_backwards() -> void:
	var s := _state(45.0)
	s.soldiers.add(SCATTER, -4.0, 0.0, -4.0, 0.0, 150.0)
	_put_boss(s, 4.0, -0.5)
	WeaponSim.run(s)
	for d: float in _drifts(s):
		assert_true(absf(d) < 1e6, "every pellet still moves along -z")
	ProjectileSim.run(s)
	for i in s.projectiles.count:
		assert_lt(s.projectiles.pos_z[i], 0.0)


## Two soldiers in the same column whose aims cross the boss's line in different columns: their
## shots are not merged into one bullet, and the total damage is kept.
func test_shots_aimed_at_different_columns_do_not_merge() -> void:
	var s := _state(30.0, 1)
	s.soldiers.add(RIFLE, 0.1, 0.0, 0.1, 0.0, 100.0)
	s.soldiers.add(RIFLE, 0.1, -5.0, 0.1, -5.0, 100.0)
	s.soldiers.add(RIFLE, 0.1, 0.0, 0.1, 0.0, 100.0)
	_put_boss(s, 3.0, -6.0)
	WeaponSim.run(s)
	assert_eq(s.projectiles.count, 2, "the two at z 0 merge; the one at z -5 aims elsewhere")
	var total := 0.0
	var drifts := []
	for i in s.projectiles.count:
		total += s.projectiles.damage[i]
		drifts.append(s.projectiles.drift[i])
	assert_almost_eq(total, 30.0, 1e-4, "damage kept")
	assert_ne(drifts[0], drifts[1])


func test_the_debug_angle_overrides_the_data_and_is_hashed() -> void:
	var w := SimTestKit.world({"battle.boss_aim.max_deg": 20.0})
	var a := SimInput.new()
	a.boss_aim_deg = 0.0
	var b := SimInput.new()
	var w2 := SimTestKit.world({"battle.boss_aim.max_deg": 20.0})
	w.step(a)
	w2.step(b)
	assert_ne(w.state_hash(), w2.state_hash(), "the override is part of the state")
	var s := SimTestKit.state(w)
	assert_eq(BossAim.limit(s), 0.0, "no boss yet")
	_put_boss(s, 0.0, -10.0)
	assert_eq(BossAim.limit(s), 0.0, "0 degrees forced")
	s.boss_debug_aim = 30.0
	assert_almost_eq(BossAim.limit(s), tan(deg_to_rad(30.0)), 1e-6)
	s.boss_debug_aim = -1.0
	assert_almost_eq(BossAim.limit(s), tan(deg_to_rad(20.0)), 1e-6, "-1 follows the data")


func test_the_boss_hit_points_follow_the_multiplier() -> void:
	var plain := SimTestKit.world({"units.units.0.damage": 0})
	var more := SimTestKit.world({"units.units.0.damage": 0, "battle.boss_aim.boss_hp_mult": 1.3})
	var go := SimInput.new()
	go.skip_to_boss = true
	plain.step(go)
	more.step(go)
	assert_almost_eq(more.boss.max_hp, plain.boss.max_hp * 1.3, 1e-3)
	assert_almost_eq(more.boss.hp, more.boss.max_hp, 1e-3)


## Codex's review of PR #8: two shotguns whose fan centres reach the boss's line at the same place,
## one 6 m and one 2 m from it. Their middle pellets meet there and merge; their outer pellets land
## in different columns, so each keeps its own bullet instead of riding along another's path.
func test_fan_pellets_merge_only_where_each_pellet_lands() -> void:
	var s := _state(30.0, 1)
	s.soldiers.add(SCATTER, 0.0, 0.0, 0.0, 0.0, 150.0)
	s.soldiers.add(SCATTER, 1.0, -4.0, 1.0, -4.0, 150.0)
	_put_boss(s, 1.5, -6.0)
	WeaponSim.run(s)
	assert_eq(s.projectiles.count, 9, "5 + 4: only the middle pellets merge")
	var total := 0.0
	for i in s.projectiles.count:
		total += s.projectiles.damage[i]
	assert_almost_eq(total, 40.0, 1e-4, "damage kept")


## Boss damage from one WeaponSim step of `shooters` ([unit, x, z] each) flown until every bullet is
## gone, with merging (threshold 1) or without (threshold 1500). Merging only saves bullets: it
## must never change what the boss takes.
func _boss_damage(shooters: Array, threshold: int) -> float:
	var s := _state(20.0, threshold)
	for sh: Array in shooters:
		s.soldiers.add(sh[0], sh[1], sh[2], sh[1], sh[2], 150.0)
	_put_boss(s, 0.0, -6.0)
	WeaponSim.run(s)
	for k in 120:
		ProjectileSim.run(s)
	return 1000.0 - s.boss_hp


## PR #8 follow-up (Codex): shotguns exactly on the boss's centre line aim straight (aim 0), but
## their outer pellets still slant and land at different places for soldiers 6 m and 3 m away.
func test_fans_on_the_centre_line_merge_only_where_each_pellet_lands() -> void:
	var shooters := [[SCATTER, 0.0, 0.0], [SCATTER, 0.0, -3.0], [RIFLE, -2.0, 1.0]]
	var unmerged := _boss_damage(shooters, 1500)
	assert_eq(unmerged, 42.0, "8 pellets x 4 + the rifle's 10")
	assert_eq(_boss_damage(shooters, 1), unmerged, "merging changes nothing")


## A soldier the boss has passed (boss behind it) shoots straight (aim 0) and away from the boss.
## Another soldier's aimed shot that crosses the boss's line in that soldier's column must not
## ride along that straight bullet.
func test_a_shot_aimed_at_the_boss_never_merges_into_one_flying_away() -> void:
	var shooters := [[RIFLE, 0.1, -8.0], [RIFLE, -1.0, 0.0]]
	var unmerged := _boss_damage(shooters, 1500)
	assert_eq(unmerged, 10.0, "only the aimed shot hits")
	assert_eq(_boss_damage(shooters, 1), unmerged, "merging changes nothing")

extends GutTest
## When weapon barrels appear (P4-A4.5, D31, ARCHITECTURE.md 4.11): the early rows hold at most
## early_weapon_max of them, and a run that has shown none yet gets one in the first later row
## that reaches the squad by weapon_offer_by. Test data here: four weapon tiers, rows of three
## barrels, the lane scrolling 5 m/s from z -30 (6 s to the squad), two early rows, limit 2,
## offer by 15 s, and soldiers that do no damage so nothing breaks unless a test breaks it.

const B := "obstacles.barrels."
const WEAPON := CrateReward.Kind.WEAPON
## A weapon weight that, with the count weight it brings, makes every free draw a weapon.
const HEAVY := 100.0
const TIERS := [
	{"damage": 1.0, "rate": 1.0, "look": 0},
	{"damage": 2.0, "rate": 1.0, "look": 1},
	{"damage": 3.0, "rate": 1.0, "look": 2},
	{"damage": 4.0, "rate": 1.0, "look": 3},
]


## weapon_weight against a count weight of 1 (HEAVY: weapons only); later rows carry rewards
## with later_chance.
func _world(weapon_weight: float, later_chance: float = 0.0, extra: Dictionary = {}) -> SimWorld:
	var o := _overrides(weapon_weight, 2)
	o[B + "reward_chance"] = later_chance
	o.merge(extra, true)
	return SimTestKit.world(o)


## Places barrel row number `index` (0 first) at level time `at`, as LevelDirector would.
func _place_row(w: SimWorld, index: int, at: float = 0.0) -> void:
	var st := SimTestKit.state(w)
	st.level_time = at
	st.crates_scheduled = index + 1
	st.pending_crates = 1
	CrateSim.flush(st)


func _weapons(w: SimWorld, first: int = 0) -> int:
	var n := 0
	for i in range(first, w.crates.count):
		n += 1 if w.crates.reward[i] == WEAPON else 0
	return n


func _break(w: SimWorld, i: int) -> void:
	var st := SimTestKit.state(w)
	CrateSim.damage(st, i, st.crates.hp[i], st.crates.x[i], st.crates.z[i])


func test_the_early_rows_hold_at_most_the_limit_whatever_they_would_have_drawn() -> void:
	# Weapon-heavy weights: unlimited, every early barrel a weapon until the tiers run out (3).
	for limit: int in [0, 1, 2, 3, 100]:
		for run_seed in range(1, 6):
			var w := SimTestKit.world(_overrides(HEAVY, limit), RunConfig.Mode.BATTLE, run_seed)
			_place_row(w, 0)
			_place_row(w, 1)
			assert_eq(w.crates.count, 6)
			assert_eq(_weapons(w), mini(limit, 3), "limit %d, seed %d" % [limit, run_seed])
			assert_eq(SimTestKit.state(w).early_weapons, mini(limit, 3))
			for i in w.crates.count:
				assert_ne(w.crates.reward[i], CrateReward.Kind.NONE, "an early barrel is rewarded")
				assert_eq(w.crates.explosive[i], 0)


func _overrides(weapon_weight: float, limit: int) -> Dictionary:
	return {
		"units.units.0.damage": 0,
		"battle.arena.scroll_speed": 5.0,
		"battle.weapon_tiers": TIERS,
		B + "early_rows": 2,
		B + "early_weapon_max": limit,
		B + "weapon_offer_by": 15.0,
		B + "rewards.weapon.weight": weapon_weight,
		B + "rewards.count.weight": 1e-6 if weapon_weight == HEAVY else 1.0,
	}


func test_the_limit_counts_across_both_early_rows_and_not_the_rows_after() -> void:
	var w := _world(HEAVY, 1.0)
	_place_row(w, 0)
	assert_eq(_weapons(w), 2, "the first row alone reaches the limit")
	_place_row(w, 1)
	assert_eq(_weapons(w), 2, "the second early row adds none")
	_place_row(w, 2, 1.0)
	assert_eq(_weapons(w), 3, "a later row may hold the third: the limit is on the opening only")


func test_a_barrel_over_the_limit_draws_another_reward_with_the_same_random_draws() -> void:
	# The same seed with and without the limit: same hit points (same draws), same weapons up to
	# the limit, and each barrel over it another reward.
	for run_seed in range(1, 21):
		var free := SimTestKit.world(_overrides(1.0, 100), RunConfig.Mode.BATTLE, run_seed)
		var capped := SimTestKit.world(_overrides(1.0, 1), RunConfig.Mode.BATTLE, run_seed)
		for w: SimWorld in [free, capped]:
			_place_row(w, 0)
			_place_row(w, 1)
		assert_eq(capped.crates.hp, free.crates.hp, "seed %d: the draws stay in step" % run_seed)
		assert_eq(_weapons(capped), mini(_weapons(free), 1), "seed %d" % run_seed)
		var seen := 0
		for i in free.crates.count:
			if free.crates.reward[i] != WEAPON or seen == 0:
				assert_eq(capped.crates.reward[i], free.crates.reward[i])
			else:
				assert_ne(capped.crates.reward[i], WEAPON)
				assert_ne(capped.crates.reward[i], CrateReward.Kind.NONE)
			seen += 1 if free.crates.reward[i] == WEAPON else 0
		# The row after the opening shows whether the last early barrel drew as often as before.
		for w: SimWorld in [free, capped]:
			_place_row(w, 2, 1.0)
		assert_eq(capped.crates.hp, free.crates.hp, "seed %d: the next row too" % run_seed)


func test_a_run_without_a_weapon_barrel_is_offered_one_in_the_middle_of_a_later_row() -> void:
	# No weapon weight and no rewards after the opening: only the offer can make a weapon barrel.
	var w := _world(0.0, 0.0, {B + "explosive_chance": 1.0})
	_place_row(w, 0)
	_place_row(w, 1)
	assert_eq(_weapons(w), 0, "the offer never acts on an early row")
	_place_row(w, 2, 1.0)
	assert_eq(_weapons(w, 6), 1)
	assert_eq(w.crates.reward[7], WEAPON, "the middle one of three")
	assert_almost_eq(w.crates.x[7], 0.0, 1e-4)
	assert_eq(w.crates.explosive[7], 0, "the offered barrel is never a powder keg")
	assert_eq(w.crates.explosive[6] + w.crates.explosive[8], 2, "its neighbours drew as usual")
	assert_eq(SimTestKit.state(w).weapons_offered, 1)
	assert_eq(w.weapon_tier, 0, "a barrel to break, not an upgrade")


func test_the_offered_barrel_makes_the_same_random_draws_as_the_one_it_replaces() -> void:
	# The same seed with the offer on and off: the offered row and the row after it keep their
	# hit points, so every barrel drew exactly as often.
	for run_seed in range(1, 21):
		var worlds: Array[SimWorld] = []
		for by: float in [15.0, 0.0]:
			var o := _overrides(0.0, 2)
			o[B + "reward_chance"] = 0.5
			o[B + "weapon_offer_by"] = by
			var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, run_seed)
			for row in 4:
				_place_row(w, row, float(row))
			worlds.append(w)
		assert_eq(_weapons(worlds[0]), 1, "seed %d" % run_seed)
		assert_eq(_weapons(worlds[1]), 0)
		assert_eq(
			worlds[0].crates.hp, worlds[1].crates.hp, "seed %d: the draws stay in step" % run_seed
		)
		for i in worlds[0].crates.count:
			if i != 7:
				assert_eq(worlds[0].crates.reward[i], worlds[1].crates.reward[i], "barrel %d" % i)


func test_the_offer_is_made_once_and_missing_it_brings_no_other() -> void:
	var w := _world(0.0)
	_place_row(w, 0)
	_place_row(w, 1)
	_place_row(w, 2, 1.0)
	assert_eq(_weapons(w), 1)
	# The lane carries every barrel past the squad unbroken.
	SimTestKit.run(w, SimTestKit.seconds(13.0), SimTestKit.input(0.0, 0, true))
	assert_eq(w.crates.count, 0)
	assert_eq(w.weapon_tier, 0, "missed: nothing is given")
	_place_row(w, 3, 8.0)
	assert_eq(_weapons(w), 0, "and no second offer")


func test_no_offer_when_the_opening_already_showed_a_weapon_barrel() -> void:
	var w := _world(HEAVY)
	_place_row(w, 0)
	_place_row(w, 1)
	assert_eq(_weapons(w), 2)
	_place_row(w, 2, 1.0)
	assert_eq(_weapons(w, 6), 0, "reward_chance 0 and no offer: plain barrels")


func test_the_offer_goes_by_when_the_row_reaches_the_squad() -> void:
	# 6 s from the spawn line to the squad: a row placed at 9 s arrives at 15 s.
	var on_time := _world(0.0)
	_place_row(on_time, 2, 9.0)
	assert_eq(_weapons(on_time), 1, "arrives at 15.0 s: offered")
	var late := _world(0.0)
	_place_row(late, 2, 9.0 + SimTestKit.DT)
	assert_eq(_weapons(late), 0, "arrives one step after 15 s: not offered")
	# A row released late stands further along the lane (barrel_lead) and arrives sooner.
	var lead := _world(0.0)
	SimTestKit.state(lead).barrel_lead = 1.0
	_place_row(lead, 2, 10.0)
	assert_almost_eq(lead.crates.z[0], -25.0, 1e-4)
	assert_eq(_weapons(lead), 1, "placed at 10 s but 5 m nearer: arrives at 15.0 s")
	# The offer stays open for the first row that is on time, not the first row of all.
	var w := _world(0.0, 0.0, {B + "weapon_offer_by": 8.0})
	_place_row(w, 2, 3.0)
	assert_eq(_weapons(w), 0, "arrives at 9 s, after 8 s")


func test_no_offer_when_it_is_off_or_the_weapon_cannot_rise() -> void:
	var off := _world(0.0, 0.0, {B + "weapon_offer_by": 0.0})
	_place_row(off, 2, 1.0)
	assert_eq(_weapons(off), 0)
	var top := _world(0.0)
	SimTestKit.state(top).weapon_tier = TIERS.size() - 1
	_place_row(top, 2, 1.0)
	assert_eq(_weapons(top), 0, "a barrel that could not raise the weapon is never shown")
	assert_eq(SimTestKit.state(top).weapons_offered, 0)


func test_breaking_the_offered_barrel_raises_the_weapon_and_later_ones_reach_the_top() -> void:
	var w := _world(HEAVY, 1.0, {B + "early_weapon_max": 0})
	_place_row(w, 0)
	_place_row(w, 1)
	assert_eq(_weapons(w), 0)
	_place_row(w, 2, 1.0)
	for row in range(3, 6):
		for i in w.crates.count:
			if w.crates.reward[i] == WEAPON and w.crates.hp[i] > 0.0:
				_break(w, i)
		_place_row(w, row, 20.0 + row)
	for i in w.crates.count:
		if w.crates.reward[i] == WEAPON and w.crates.hp[i] > 0.0:
			_break(w, i)
	assert_eq(
		w.weapon_tier, TIERS.size() - 1, "the limit and the offer leave the top tier in reach"
	)


func test_a_new_run_starts_with_the_counts_at_zero() -> void:
	var reg := SimTestKit.registry(_overrides(HEAVY, 2))
	var first := SimWorld.new(RunConfig.new(7), reg)
	_place_row(first, 0)
	assert_gt(SimTestKit.state(first).weapons_offered, 0)
	var again := SimWorld.new(RunConfig.new(7), reg)
	assert_eq(SimTestKit.state(again).weapons_offered, 0)
	assert_eq(SimTestKit.state(again).early_weapons, 0)
	_place_row(again, 0)
	assert_eq(again.crates.reward, first.crates.reward, "the same seed draws the same row")
	assert_eq(again.state_hash(), first.state_hash())


func test_both_counts_are_part_of_the_state_hash() -> void:
	var w := _world(0.0)
	var before := w.state_hash()
	SimTestKit.state(w).weapons_offered += 1
	var offered := w.state_hash()
	assert_ne(offered, before)
	SimTestKit.state(w).early_weapons += 1
	assert_ne(w.state_hash(), offered)

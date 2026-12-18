extends GutTest
## The shipped weapon pacing (P4-A4.5, D31): the two opening barrel rows hold at most two weapon
## barrels whatever the seed, so the opening alone never gives the top weapon, and the new fields
## are checked like the rest of obstacles.json.

const WEAPON := CrateReward.Kind.WEAPON
const SEEDS := 400


func _opening_weapons(reg: DataRegistry, run_seed: int) -> PackedInt32Array:
	var w := SimWorld.new(RunConfig.new(run_seed), reg)
	w.step(SimInput.new())
	var kinds := w.crates.reward
	for kind in kinds:
		assert_ne(kind, CrateReward.Kind.NONE, "seed %d: an opening barrel is rewarded" % run_seed)
	return kinds


func _count(kinds: PackedInt32Array) -> int:
	return kinds.count(WEAPON)


func test_real_values() -> void:
	var reg := DataRegistry.load_dir()
	assert_eq(reg.obstacles.early_rows, 2)
	assert_eq(reg.obstacles.early_weapon_max, 2)
	assert_almost_eq(reg.obstacles.weapon_offer_by, 15.0, 1e-6)
	var top := reg.battle.weapon_look.size() - 1
	assert_eq(top, 3)
	assert_lt(reg.obstacles.early_weapon_max, top, "the opening alone cannot reach the top tier")


func test_the_opening_rows_hold_min_of_two_and_what_they_drew_before() -> void:
	var now := DataRegistry.load_dir()
	var free := DataRegistry.load_dir()
	free.obstacles.early_weapon_max = 100
	var drawn := PackedInt32Array([0, 0, 0, 0])
	for run_seed in range(1, SEEDS + 1):
		var before := _count(_opening_weapons(free, run_seed))
		var after := _count(_opening_weapons(now, run_seed))
		drawn[before] += 1
		assert_eq(after, mini(before, 2), "seed %d" % run_seed)
	for n in 4:
		assert_gt(drawn[n], 0, "an opening that drew %d weapon barrels was covered" % n)


## Through the real schedule: a run whose opening showed no weapon barrel has one by the time
## the last row that can still arrive by 15 s has been placed (rows take 8 s to arrive).
func test_a_run_whose_opening_had_no_weapon_is_offered_one_by_fifteen_seconds() -> void:
	var reg := DataRegistry.load_dir()
	var safe := SimInput.new()
	safe.invincible = true
	var bare := 0
	var offered := 0
	for run_seed in range(1, 121):
		var w := SimWorld.new(RunConfig.new(run_seed), reg)
		w.step(safe)
		if w.crates.reward.count(WEAPON) > 0:
			continue
		bare += 1
		var st := SimTestKit.state(w)
		while st.level_time <= 7.0:
			w.step(safe)
		if st.crates_scheduled > reg.obstacles.early_rows:
			offered += 1
			assert_gt(st.weapons_offered, 0, "seed %d" % run_seed)
	assert_gt(bare, 3, "openings without a weapon barrel were covered")
	assert_gt(offered, 3)


func _real_docs() -> Dictionary:
	var docs := {}
	for file in DataRegistry.FILES:
		var path := "%s/%s.json" % [DataRegistry.DATA_DIR, file]
		docs[file] = JSON.parse_string(FileAccess.get_file_as_string(path))
	return docs


func _assert_rejected(docs: Dictionary, message: String) -> void:
	var reg := DataRegistry.from_dicts(docs)
	assert_false(reg.is_valid())
	assert_string_contains("\n".join(reg.errors), message)


func test_bad_pacing_fields_are_rejected() -> void:
	var docs := _real_docs()
	docs["obstacles"]["barrels"]["early_weapon_max"] = -1
	_assert_rejected(docs, "barrels.early_weapon_max: must be >= 0")
	docs = _real_docs()
	docs["obstacles"]["barrels"]["early_weapon_max"] = 1.5
	_assert_rejected(docs, "barrels.early_weapon_max: expected a whole number")
	docs = _real_docs()
	(docs["obstacles"]["barrels"] as Dictionary).erase("early_weapon_max")
	_assert_rejected(docs, "barrels: missing field 'early_weapon_max'")
	docs = _real_docs()
	docs["obstacles"]["barrels"]["weapon_offer_by"] = -1.0
	_assert_rejected(docs, "barrels.weapon_offer_by: must be >= 0")
	docs = _real_docs()
	(docs["obstacles"]["barrels"] as Dictionary).erase("weapon_offer_by")
	_assert_rejected(docs, "barrels: missing field 'weapon_offer_by'")


func test_early_rows_need_a_reward_besides_the_weapon() -> void:
	var docs := _real_docs()
	for kind: String in ["count", "spd", "atk"]:
		docs["obstacles"]["barrels"]["rewards"][kind]["weight"] = 0.0
	_assert_rejected(docs, "barrels.rewards: early rows need a reward besides weapon")

extends GutTest
## The shipped boss pressure (P4-A5, D32, E11): the share of the field a charge or a jump may take
## in each health phase, the unchanged smash and enrage, the boss's hit points growing with the
## army's power to the 0.85, and the boss-fight refill. The schema bounds the new fields.


func test_real_values() -> void:
	var reg := DataRegistry.load_dir()
	assert_true(reg.is_valid(), str(reg.errors))
	var boss := reg.bosses[reg.levels[0].boss]
	assert_eq(Array(boss.hit_ratio), [0.35, 0.45, 0.55].map(_f32), "charge")
	assert_eq(Array(boss.jump_hit_ratio), [0.3, 0.4, 0.5].map(_f32), "jump")
	assert_eq(Array(boss.smash_hit_ratio), [0.12, 0.15, 0.15].map(_f32), "the smash is unchanged")
	assert_almost_eq(boss.enrage_hit_ratio, 0.6, 1e-6, "the enrage is unchanged")
	assert_almost_eq(reg.levels[0].boss_power_exponent, 0.85, 1e-6)
	assert_eq(reg.battle.boss_refill_wait, 2.0)
	assert_eq(reg.battle.boss_refill_rate, 15.0)
	assert_eq(reg.battle.boss_rescue_max, 90)


## What BossStrike.cap makes of the ratios for a full field of 300.
func test_the_most_a_full_field_loses_to_each_attack() -> void:
	var boss := DataRegistry.load_dir().bosses[0]
	var caps := func(ratios: PackedFloat32Array) -> Array:
		var out := []
		for r in ratios:
			out.append(maxi(1, floori(SoldierStore.CAPACITY * r + 1e-6)))
		return out
	# 0.35 and 0.45 are a hair below themselves as 32-bit floats, so 300 x 0.35 floors to 104.
	assert_eq(caps.call(boss.hit_ratio), [104, 134, 165])
	assert_eq(caps.call(boss.jump_hit_ratio), [90, 120, 150])
	assert_eq(caps.call(boss.smash_hit_ratio), [36, 45, 45])


func test_the_boss_has_more_hit_points_against_a_stronger_army() -> void:
	var level := DataRegistry.load_dir().levels[0]
	var at_par := level.boss_hp(level.end_power)
	assert_almost_eq(level.boss_hp(level.end_power * 4.0) / at_par, pow(4.0, 0.85), 1e-3)
	assert_almost_eq(level.boss_hp(level.end_power * 0.5) / at_par, pow(0.5, 0.85), 1e-3)


func test_the_schema_bounds_the_new_fields() -> void:
	for bad: Array in [
		["bosses.bosses.0.phases.0.hit_ratio", 0.61],
		["bosses.bosses.0.jump.phases.0.hit_ratio", 0.61],
		["battle.boss_refill.wait", -1.0],
		["battle.boss_refill.rate", 0.0],
		["battle.boss_refill.rescue_max", 301],
		["battle.boss_refill.rescue_max", 1.5],
	]:
		var docs := SimTestKit.docs()
		docs["bosses"]["bosses"][0].merge(SimTestKit.boss_moves_doc(), true)
		_put(docs, bad[0], bad[1])
		assert_false(DataRegistry.from_dicts(docs).is_valid(), "%s = %s" % bad)


func test_the_refill_section_is_required() -> void:
	var docs := SimTestKit.docs()
	docs["battle"].erase("boss_refill")
	assert_false(DataRegistry.from_dicts(docs).is_valid())


func _f32(v: float) -> float:
	return PackedFloat32Array([v])[0]


func _put(docs: Dictionary, key: String, value: Variant) -> void:
	var parts := key.split(".")
	var node: Variant = docs
	for i in parts.size() - 1:
		node = node[int(parts[i])] if node is Array else node[parts[i]]
	node[parts[parts.size() - 1]] = value

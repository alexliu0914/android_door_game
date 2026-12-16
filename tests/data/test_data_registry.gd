extends GutTest
## DataRegistry must accept the real data and reject each kind of mistake with a message that
## names the file and the field, before any battle starts.

const BAD_DIR := "res://tests/data/fixtures/bad_negative_hp"


func test_real_data_is_valid() -> void:
	var registry := DataRegistry.load_dir()
	assert_eq(registry.errors, PackedStringArray())
	assert_eq(registry.units.size(), 2)
	assert_eq(registry.enemies.size(), 1)


func test_real_data_matches_game_balance_tables() -> void:
	var registry := DataRegistry.load_dir()
	var assault := registry.units[registry.unit_index("assault")]
	assert_eq(
		[assault.hp, assault.damage, assault.fire_rate, assault.attack_range],
		[100.0, 10.0, 3.0, 18.0]
	)
	var shotgun := registry.units[registry.unit_index("shotgun")]
	assert_eq(
		[
			shotgun.hp,
			shotgun.damage,
			shotgun.shots,
			shotgun.fire_rate,
			shotgun.attack_range,
			shotgun.power_cost,
			shotgun.row_priority,
			shotgun.spread_deg,
		],
		[150.0, 8.0, 5, 1.5, 9.0, 2.0, 2, 30.0],
		"GAME_BALANCE.md 3: shotgun"
	)
	var grunt := registry.enemies[registry.enemy_index("grunt")]
	assert_eq([grunt.hp, grunt.speed, grunt.armor, grunt.melee_dps], [30.0, 3.0, 0.0, 20.0])


func test_ids_become_indices() -> void:
	var registry := DataRegistry.load_dir()
	assert_eq(registry.battle.squad_unit, registry.unit_index("assault"))
	assert_eq(registry.battle.stress_enemy, registry.enemy_index("grunt"))
	assert_eq(registry.levels[0].wave_enemy, registry.enemy_index("grunt"))
	assert_eq(registry.levels[0].boss, registry.boss_index("brute"))
	assert_eq(registry.unit_index("no_such_unit"), -1)


func test_broken_data_dir_is_rejected() -> void:
	var registry := DataRegistry.load_dir(BAD_DIR)
	assert_false(registry.is_valid())
	assert_eq(registry.errors.size(), 1)
	assert_string_contains(registry.errors[0], "units.json: units[0].hp: must be >= 1")


func test_missing_field_is_rejected() -> void:
	var docs := _real_docs()
	(docs["enemies"]["enemies"][0] as Dictionary).erase("speed")
	_assert_rejected(docs, "enemies.json: enemies[0]: missing field 'speed'")


func test_unknown_field_is_rejected() -> void:
	var docs := _real_docs()
	docs["units"]["units"][0]["hp_typo"] = 3
	_assert_rejected(docs, "units.json: units[0]: unknown field 'hp_typo'")


func test_wrong_type_is_rejected() -> void:
	var docs := _real_docs()
	docs["battle"]["arena"]["lane_width"] = "9"
	_assert_rejected(docs, "battle.json: arena.lane_width: expected a number")


func test_fraction_in_int_field_is_rejected() -> void:
	var docs := _real_docs()
	docs["battle"]["squad"]["start_soldiers"] = 2.5
	_assert_rejected(docs, "battle.json: squad.start_soldiers: expected a whole number")


func test_value_above_store_capacity_is_rejected() -> void:
	var docs := _real_docs()
	docs["battle"]["stress"]["soldiers"] = 301
	_assert_rejected(docs, "battle.json: stress.soldiers: must be <= 300")


func test_volley_threshold_is_loaded_from_battle_json() -> void:
	var registry := DataRegistry.load_dir()
	assert_eq(registry.battle.merge_threshold, 3)


func test_volley_threshold_below_one_is_rejected() -> void:
	var docs := _real_docs()
	docs["battle"]["volley"]["merge_threshold"] = 0
	_assert_rejected(docs, "battle.json: volley.merge_threshold: must be >= 1")


func test_volley_threshold_above_store_capacity_is_rejected() -> void:
	var docs := _real_docs()
	docs["battle"]["volley"]["merge_threshold"] = 1501
	_assert_rejected(docs, "battle.json: volley.merge_threshold: must be <= 1500")


func test_duplicate_id_is_rejected() -> void:
	var docs := _real_docs()
	var units := docs["units"]["units"] as Array
	units.append((units[0] as Dictionary).duplicate())
	_assert_rejected(docs, "units.json: units[%d].id: duplicate id 'assault'" % (units.size() - 1))


func test_unknown_reference_is_rejected() -> void:
	var docs := _real_docs()
	docs["battle"]["stress"]["enemy"] = "dragon"
	_assert_rejected(docs, "battle.json: stress.enemy: no such id in enemies.json")
	docs = _real_docs()
	docs["levels"]["levels"][0]["waves"]["enemy"] = "dragon"
	_assert_rejected(docs, "levels.json: levels[0].waves.enemy: no such id in enemies.json")
	docs = _real_docs()
	docs["levels"]["levels"][0]["boss"]["id"] = "dragon"
	_assert_rejected(docs, "levels.json: levels[0].boss.id: no such id in bosses.json")


func test_bad_id_format_is_rejected() -> void:
	var docs := _real_docs()
	docs["units"]["units"][0]["id"] = "Assault Guy"
	_assert_rejected(docs, "units.json: units[0].id: expected an id")


func test_every_error_is_reported_at_once() -> void:
	var docs := _real_docs()
	docs["units"]["units"][0]["hp"] = 0
	docs["enemies"]["enemies"][0]["speed"] = -1
	var registry := DataRegistry.from_dicts(docs)
	assert_eq(registry.errors.size(), 2)


func _real_docs() -> Dictionary:
	var docs := {}
	for file in DataRegistry.FILES:
		var text := FileAccess.get_file_as_string("res://data/%s.json" % file)
		docs[file] = JSON.parse_string(text)
	return docs


func _assert_rejected(docs: Dictionary, expected: String) -> void:
	var registry := DataRegistry.from_dicts(docs)
	assert_false(registry.is_valid(), "data with a mistake must be rejected")
	var found := false
	for error in registry.errors:
		found = found or error.begins_with(expected)
	assert_true(found, "expected an error starting with '%s', got %s" % [expected, registry.errors])


func test_the_first_level_sends_waves_of_thirty_six() -> void:
	# GAME_BALANCE 11: 90 x 12 / 30 = 36.
	var registry := DataRegistry.load_dir()
	var level := registry.levels[0]
	assert_eq(level.wave_size(registry.enemies[level.wave_enemy].hp), 36)


func test_a_wave_size_on_a_rounding_edge_is_rejected() -> void:
	# 90 x 3.5 / 30 = 10.5: a tiny tweak of any of the three would jump a whole enemy.
	var docs := _real_docs()
	docs["levels"]["levels"][0]["waves"]["ttk"] = 3.5
	_assert_rejected(docs, "levels.json: levels[0].waves.ttk: the wave size")


func test_a_crate_due_after_the_boss_is_rejected() -> void:
	# The boss clears the lane; a crate still on its way (or not yet due) would vanish unseen.
	var docs := _real_docs()
	var level: Dictionary = docs["levels"]["levels"][0]
	# The rule is about the fixed schedule, so this level uses one instead of encounters.
	level.erase("encounters")
	level["barrel_rows"] = {"count": 20, "first_at": -4.0, "interval": 4.0}
	_assert_rejected(
		docs, "levels.json: levels[0].barrel_rows: the last row has crossed the squad only at"
	)

extends GutTest
## data/battle.json squad formation fields and units.json row_priority: the real values and
## each kind of mistake being rejected with a message naming the field.


func test_starting_formation_deeper_than_despawn_line_is_rejected() -> void:
	var docs := _real_docs()
	docs["battle"]["squad"]["start_soldiers"] = 300
	docs["battle"]["stress"]["soldiers"] = 1
	docs["battle"]["arena"]["despawn_z"] = 5.0
	_assert_rejected(
		docs, "battle.json: arena.despawn_z: must lie behind the deepest formation row"
	)


func test_stress_formation_deeper_than_despawn_line_is_rejected() -> void:
	var docs := _real_docs()
	docs["battle"]["arena"]["despawn_z"] = 5.0
	_assert_rejected(
		docs, "battle.json: arena.despawn_z: must lie behind the deepest formation row"
	)


func test_formation_wider_than_lane_is_rejected() -> void:
	# Only a row formation has full rows; D22 made the real data round, so this sets shape "rows".
	var docs := _real_docs()
	docs["battle"]["squad"]["shape"] = "rows"
	docs["battle"]["squad"]["formation_max_width_ratio"] = 1.0
	_assert_rejected(docs, "battle.json: squad.formation_max_width_ratio: a full row is")


func test_old_formation_columns_field_is_rejected() -> void:
	var docs := _real_docs()
	docs["battle"]["squad"]["formation_columns"] = 16
	_assert_rejected(docs, "battle.json: squad: unknown field 'formation_columns'")


func test_formation_fields_are_required() -> void:
	var docs := _real_docs()
	(docs["battle"]["squad"] as Dictionary).erase("formation_aspect")
	_assert_rejected(docs, "battle.json: squad: missing field 'formation_aspect'")


func test_formation_move_speed_must_be_positive() -> void:
	var docs := _real_docs()
	docs["battle"]["squad"]["formation_move_speed"] = 0
	_assert_rejected(docs, "battle.json: squad.formation_move_speed: must be >= 0.1")


func test_unit_without_row_priority_is_rejected() -> void:
	var docs := _real_docs()
	(docs["units"]["units"][0] as Dictionary).erase("row_priority")
	_assert_rejected(docs, "units.json: units[0]: missing field 'row_priority'")


func test_real_formation_is_round_and_fits_a_full_field_in_the_lane() -> void:
	# D22: a dense round formation; 300 soldiers 0.42 m apart are about 7.6 m across.
	var b := DataRegistry.load_dir().battle
	assert_eq(b.formation_shape, BattleDef.SHAPE_CIRCLE)
	assert_lt(2.0 * b.circle_radius(300), b.lane_width)
	assert_eq(DataRegistry.load_dir().units[0].row_priority, 3, "assault sits in the middle")


func test_an_unknown_shape_is_rejected() -> void:
	var docs := _real_docs()
	docs["battle"]["squad"]["shape"] = "triangle"
	_assert_rejected(docs, "battle.json: squad.shape: must be one of rows, circle")


func _real_docs() -> Dictionary:
	var docs := {}
	for file in DataRegistry.FILES:
		docs[file] = JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % file))
	return docs


func _assert_rejected(docs: Dictionary, expected: String) -> void:
	var registry := DataRegistry.from_dicts(docs)
	assert_false(registry.is_valid(), "data with a mistake must be rejected")
	var found := false
	for error in registry.errors:
		found = found or error.begins_with(expected)
	assert_true(found, "expected an error starting with '%s', got %s" % [expected, registry.errors])

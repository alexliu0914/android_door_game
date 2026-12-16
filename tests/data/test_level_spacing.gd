extends GutTest
## Gate rows, barrel rows and spike traps enter at the same place and scroll at the same speed, so
## two due at the same moment lie on top of each other (LevelRules, ARCHITECTURE.md 4.11).


func _docs(gate_first: float, barrel_first: float, spike_first: float) -> Dictionary:
	var docs := {}
	for file in DataRegistry.FILES:
		var text := FileAccess.get_file_as_string("res://data/%s.json" % file)
		docs[file] = JSON.parse_string(text)
	var level: Dictionary = docs["levels"]["levels"][0]
	# These rules are about the fixed schedule, so the level uses one instead of encounters.
	level.erase("encounters")
	# These schedules span the old 120 s level; fixing the duration keeps the test about spacing.
	level["duration"] = 120
	level["gate_rows"] = {"count": 11, "first_at": gate_first, "interval": 9.0}
	level["barrel_rows"] = {"count": 11, "first_at": barrel_first, "interval": 9.0}
	level["spikes"] = {"count": 8, "first_at": spike_first, "interval": 10.0}
	return docs


func _errors(docs: Dictionary) -> PackedStringArray:
	return DataRegistry.from_dicts(docs).errors


func test_schedules_that_stay_apart_are_accepted() -> void:
	assert_eq(_errors(_docs(1.0, 5.0, 17.5)), PackedStringArray())


func test_spikes_placed_on_a_gate_row_are_rejected() -> void:
	# 15 + 10 x 4 = 1 + 9 x 6 = 55 s.
	var expected := "levels.json: levels[0].spikes: trap 4 enters at 55.0 s, on top of gate row 6"
	assert_eq(
		_errors(_docs(1.0, 5.0, 15.0)), PackedStringArray([expected + "; keep them 0.20 s apart"])
	)


func test_spikes_placed_on_a_barrel_row_are_rejected() -> void:
	# 2.1 + 10 x 3 = 32.1 s, a barrel row is due at 5 + 9 x 3 = 32 s.
	var errors := _errors(_docs(1.0, 5.0, 2.1))
	assert_eq(errors.size(), 1)
	assert_string_starts_with(
		errors[0], "levels.json: levels[0].spikes: trap 3 enters at 32.1 s, on top of barrel row 3"
	)


func test_barrels_placed_on_a_gate_row_are_rejected() -> void:
	var errors := _errors(_docs(1.0, 0.9, 17.5))
	assert_eq(errors.size(), 1)
	assert_string_starts_with(
		errors[0], "levels.json: levels[0].barrel_rows: row 0 enters at 0.9 s, on top of gate row 0"
	)

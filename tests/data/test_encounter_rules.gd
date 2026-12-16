extends GutTest
## Data checks of the seeded encounter rules (D24, EncounterRules).


func _docs() -> Dictionary:
	var docs := {}
	for file in DataRegistry.FILES:
		var text := FileAccess.get_file_as_string("res://data/%s.json" % file)
		docs[file] = JSON.parse_string(text)
	return docs


func _encounters(docs: Dictionary) -> Dictionary:
	return docs["levels"]["levels"][0]["encounters"]


func _errors(docs: Dictionary) -> PackedStringArray:
	return DataRegistry.from_dicts(docs).errors


func _assert_error(docs: Dictionary, start: String) -> void:
	var found := false
	for error in _errors(docs):
		found = found or error.begins_with("levels.json: levels[0].encounters." + start)
	assert_true(found, "expected an error starting with encounters.%s" % start)


func test_the_shipped_level_uses_encounters_and_is_valid() -> void:
	var docs := _docs()
	assert_true(docs["levels"]["levels"][0].has("encounters"))
	assert_eq(_errors(docs), PackedStringArray())


func test_both_schedule_sources_at_once_are_rejected() -> void:
	var docs := _docs()
	docs["levels"]["levels"][0]["gate_rows"] = {"count": 2, "first_at": 1.0, "interval": 4.0}
	_assert_error(docs, "use either encounters")


func test_a_range_the_wrong_way_round_is_rejected() -> void:
	var docs := _docs()
	_encounters(docs)["gate_rows"] = {"min": 22, "max": 18}
	_assert_error(docs, "gate_rows: min must not exceed max")


func test_rows_that_cannot_all_fit_before_the_boss_are_rejected() -> void:
	var docs := _docs()
	_encounters(docs)["gate_rows"] = {"min": 60, "max": 60}
	_assert_error(docs, "the most rows at their least gaps")


func test_a_first_row_too_close_to_the_opening_barrel_row_is_rejected() -> void:
	var docs := _docs()
	_encounters(docs)["first_at"] = _encounters(docs)["opening_barrel_at"]
	_assert_error(docs, "first_at")

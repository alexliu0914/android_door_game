extends GutTest
## The boss clears the lane the moment the level's duration is up (LevelDirector.start_boss), so
## every gate row, barrel row and spike trap must have crossed the squad's front by then, or a row
## the player shot up vanishes without paying out (LevelRules).

const TRAVEL := 8.0  # spawn_z −40 m at 5 m/s, as in data/battle.json


func _errors(gate_first: float) -> PackedStringArray:
	var docs := {}
	for file in DataRegistry.FILES:
		var text := FileAccess.get_file_as_string("res://data/%s.json" % file)
		docs[file] = JSON.parse_string(text)
	var level: Dictionary = docs["levels"]["levels"][0]
	# These rules are about the fixed schedule, so the level uses one instead of encounters.
	level.erase("encounters")
	level["duration"] = 45
	level["gate_rows"] = {"count": 10, "first_at": gate_first, "interval": 4.0}
	level["barrel_rows"] = {"count": 1, "first_at": -4.0, "interval": 4.0}
	level["spikes"] = {"count": 1, "first_at": 7.5, "interval": 6.0}
	return DataRegistry.from_dicts(docs).errors


func test_a_row_arriving_as_the_boss_comes_is_rejected() -> void:
	# 1 + 4 x 9 + 8 = 45 s: it reaches the front as the lane is cleared and never crosses it.
	var errors := _errors(1.0)
	assert_eq(errors.size(), 1)
	assert_string_starts_with(errors[0], "levels.json: levels[0].gate_rows: the last row")


func test_a_row_that_crosses_before_the_boss_is_accepted() -> void:
	assert_eq(_errors(0.5), PackedStringArray())

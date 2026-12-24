extends GutTest
## The random mode plays exactly as recorded (RandomModeGolden). A failure here while working on
## hand-made levels means the shared code changed the old mode: fix the code, not the file.

var _registry: DataRegistry
var _golden: Dictionary


func before_all() -> void:
	_registry = DataRegistry.load_dir()
	_golden = RandomModeGolden.load_golden()


func test_room_and_distances_are_as_recorded() -> void:
	var limits := RandomModeGolden.limits(_registry)
	assert_eq(limits.size(), (_golden["limits"] as Dictionary).size())
	for key: String in limits:
		assert_almost_eq(float(limits[key]), float(_golden["limits"][key]), 1e-6, key)


func test_every_opening_is_as_recorded() -> void:
	var openings: Dictionary = _golden["openings"]
	assert_eq(openings.size(), RandomModeGolden.OPENING_SEEDS)
	for run_seed: String in openings:
		var now := RandomModeGolden.opening(_registry, int(run_seed))
		assert_eq(now, openings[run_seed], "seed %s" % run_seed)


func test_openings_differ_from_seed_to_seed() -> void:
	var seen := {}
	for text: String in (_golden["openings"] as Dictionary).values():
		seen[text] = true
	assert_eq(seen.size(), RandomModeGolden.OPENING_SEEDS)


func test_whole_games_end_as_recorded() -> void:
	var games: Dictionary = _golden["games"]
	assert_eq(games.size(), RandomModeGolden.GAMES.size())
	for game: Array in RandomModeGolden.GAMES:
		var name := "%s %d" % game
		var now := RandomModeGolden.play(_registry, game[0], game[1])
		for key: String in now:
			assert_eq(
				str(now[key]), str(_as_now(games[name][key], now[key])), "%s: %s" % [name, key]
			)


## JSON knows only one kind of number.
static func _as_now(value: Variant, like: Variant) -> Variant:
	return int(value) if like is int else value

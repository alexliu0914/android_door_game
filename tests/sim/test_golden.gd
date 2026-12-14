extends GutTest
## Determinism baseline (TEST_PLAN.md 3.3, ROADMAP P1-9): each scenario's state_hash() equals
## tests/golden/p1.json, and running it twice in one process gives the same hash.

var _registry := DataRegistry.load_dir()
var _golden := GoldenScenarios.load_golden()


func test_golden_file_lists_every_scenario() -> void:
	for scenario in GoldenScenarios.names():
		assert_true(_golden.has(scenario), "missing %s; run tools/update_golden.sh" % scenario)


func test_scenarios_match_golden_hashes() -> void:
	for scenario in GoldenScenarios.names():
		var result := GoldenScenarios.run(scenario, _registry)
		assert_eq(
			result["hash"],
			str(_golden.get(scenario, {}).get("hash", "")),
			"%s changed; see TEST_PLAN.md 3.3 before running tools/update_golden.sh" % scenario
		)


func test_running_twice_gives_the_same_hash() -> void:
	for scenario in GoldenScenarios.names():
		var first := GoldenScenarios.run(scenario, _registry)
		var second := GoldenScenarios.run(scenario, _registry)
		assert_eq(first["hash"], second["hash"], scenario)


func test_battle_scenarios_exercise_combat() -> void:
	for scenario in ["battle_weave", "battle_idle"]:
		assert_gt(int(_golden[scenario]["kills"]), 0, "%s should kill enemies" % scenario)

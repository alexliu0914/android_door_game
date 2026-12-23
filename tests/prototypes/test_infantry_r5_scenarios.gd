extends GutTest
## Every situation of the prototype in every display mode: right counts, every soldier
## represented, no jumps, no flicker; and the timelines do what their names say.

const Army := preload("res://prototypes/infantry/r5/r5_army.gd")
const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Scenarios := preload("res://prototypes/infantry/r5/r5_scenarios.gd")
const Stats := preload("res://prototypes/infantry/r5/r5_army_stats.gd")
const Watch := preload("res://tests/prototypes/infantry_r5_army_watch.gd")
const FRAME := 1.0 / 60.0
## The ones with the most coming, going and walking, for the other frame rates.
const BUSY: Array[StringName] = [&"grow_100_300", &"losses_200_30", &"wall_right", &"boss_jump"]
const ENDS := {
	&"grow_1_10": 10,
	&"grow_10_30": 30,
	&"grow_30_100": 100,
	&"grow_100_300": 300,
	&"losses_300_200": 200,
	&"losses_200_30": 30,
	&"refills": 100,
	&"slides": 150,
	&"wall_left": 260,
	&"wall_right": 260,
	&"volley": 100,
	# The game counts 35 % of 200 as 69: its share is stored in single precision.
	&"boss_charge": 131,
	&"gate": 100,
}

var _army: Army


func before_all() -> void:
	_army = Army.new(5)


func test_baseline_is_steady_in_every_situation() -> void:
	_play_all(Rules.Mode.BASELINE, FRAME, 0.001)


func test_c2_is_steady_in_every_situation() -> void:
	_play_all(Rules.Mode.C2, FRAME, 0.65)


func test_c4_is_steady_in_every_situation() -> void:
	_play_all(Rules.Mode.C4, FRAME, 0.65)


func test_c2_is_steady_at_an_uneven_frame_rate() -> void:
	_play_all(Rules.Mode.C2, 1.0 / 47.0, 0.65, BUSY)


func test_c2_is_steady_on_a_120_hz_screen() -> void:
	_play_all(Rules.Mode.C2, 1.0 / 120.0, 0.65, BUSY)


func test_the_same_situation_plays_the_same_twice() -> void:
	_army.set_mode(Rules.Mode.C2)
	var results: Array = []
	for round in 2:
		var scenario := Scenarios.new(&"losses_200_30")
		scenario.begin(_army)
		while not scenario.finished():
			scenario.advance(_army, FRAME)
		var shown := _army.frame.draw_count
		var places := [_army.frame.x.slice(0, shown), _army.frame.z.slice(0, shown)]
		places.append(_army.real.link.slice(0, _army.real_count()))
		results.append(places)
	assert_eq(results[0], results[1])


func test_boss_attacks_have_the_games_warnings() -> void:
	var boss := DataRegistry.load_dir().bosses[0]
	var charge := _cues(&"boss_charge")
	assert_eq(charge.keys(), [Scenarios.Do.WARN_CHARGE, Scenarios.Do.CHARGE, Scenarios.Do.LAND])
	var warned: float = charge[Scenarios.Do.CHARGE]["at"] - charge[Scenarios.Do.WARN_CHARGE]["at"]
	assert_almost_eq(warned, boss.telegraph[0], FRAME)
	assert_eq(charge[Scenarios.Do.LAND]["fell"], floori(200 * boss.hit_ratio[0]))
	assert_eq(charge[Scenarios.Do.WARN_CHARGE]["size"], boss.strip_width[0])
	var jump := _cues(&"boss_jump")
	assert_eq(jump.keys(), [Scenarios.Do.WARN_JUMP, Scenarios.Do.LEAP, Scenarios.Do.LAND])
	assert_almost_eq(
		jump[Scenarios.Do.LAND]["at"] - jump[Scenarios.Do.WARN_JUMP]["at"],
		boss.jump_telegraph[0] + boss.jump_airtime[0],
		FRAME
	)
	assert_between(jump[Scenarios.Do.LAND]["fell"], 1, floori(200 * boss.jump_hit_ratio[0]))


func test_the_gate_reaches_the_army_when_the_soldiers_join() -> void:
	var cues := _cues(&"gate")
	var row: Dictionary = cues[Scenarios.Do.GATE]
	var travelled: float = (cues[Scenarios.Do.GATE_PASSED]["at"] - row["at"]) * row["speed"]
	assert_almost_eq(row["z"] + travelled, 0.0, 0.2)
	assert_gt(_army.frame.squad_x, 0.5, "the squad stands on the gate's right half")


func test_every_situation_has_a_title_and_an_end() -> void:
	assert_eq(Scenarios.IDS.size(), Scenarios.TITLES.size())
	for id in Scenarios.IDS:
		var scenario := Scenarios.new(id)
		assert_ne(scenario.title, "")
		assert_between(scenario.seconds, 3.0, 12.0, id)


func _play_all(
	mode: Rules.Mode, frame: float, most_error: float, ids: Array[StringName] = Scenarios.IDS
) -> void:
	for id in ids:
		var scenario := Scenarios.new(id)
		_army.set_mode(mode)
		scenario.begin(_army)
		var watch := Watch.new()
		watch.start(_army)
		while not scenario.finished():
			scenario.advance(_army, frame)
			watch.check(_army, frame)
		assert_eq(watch.problems, PackedStringArray(), "%s in mode %d" % [id, mode])
		if ENDS.has(id):
			assert_eq(_army.real_count(), ENDS[id], id)
		assert_lt(watch.mean_error, most_error, "%s: figures stay with their soldiers" % id)
		# Every situation ends with the army standing for over a second.
		assert_eq(Stats.loads(_army)[0], 0, "%s: every figure stands for somebody" % id)
		assert_lt(Stats.position_error(_army).y, 1.3, "%s: nobody far from its figure" % id)
		(
			gut
			. p(
				(
					"%-15s mode %d  error mean %.2f max %.2f  outline %.2f  speed %.2f  idle %d  falls %d new %d"
					% [
						id,
						mode,
						watch.mean_error,
						watch.worst_error,
						watch.worst_outline,
						watch.top_speed,
						watch.most_idle,
						watch.falls,
						watch.appeared
					]
				)
			)
		)


## The boss and gate cues of a situation by what they are, each with the second it came.
func _cues(id: StringName) -> Dictionary:
	var out := {}
	var scenario := Scenarios.new(id)
	_army.set_mode(Rules.Mode.C2)
	scenario.begin(_army)
	while not scenario.finished():
		for cue in scenario.advance(_army, FRAME):
			cue["at"] = scenario.time
			out[cue["do"]] = cue
	return out

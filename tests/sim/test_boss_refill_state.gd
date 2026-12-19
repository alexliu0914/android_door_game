extends GutTest
## P4-A5 (ARCHITECTURE.md 4.18): the boss-fight refill's state is part of the state hash, starts
## clean in every new run, replays identically from the same seed and inputs, and the debug army
## command leaves an ordinary run alone.

const FIELDS: PackedStringArray = [
	"boss_refill_wait", "boss_refill_credit", "boss_rescue_used", "boss_rescue_size", "front_wiped"
]


func test_every_new_field_changes_the_state_hash() -> void:
	var w := BossRefillKit.fight(30, 300)
	var s := SimTestKit.state(w)
	var base := w.state_hash()
	for field in FIELDS:
		var old: Variant = s.get(field)
		s.set(field, true if old is bool else old + 1)
		assert_ne(w.state_hash(), base, field + " is hashed")
		s.set(field, old)
	assert_eq(w.state_hash(), base)


func test_a_new_run_starts_with_the_refill_state_clean() -> void:
	var w := BossRefillKit.fight(30, 300)
	BossRefillKit.wipe(w)
	BossRefillKit.wipe(w)
	var used := SimTestKit.state(w)
	assert_true(used.boss_rescue_used and used.front_wiped)
	# What "play again", "main menu" and a new game all do: a new SimWorld (BattleApp.start_run).
	var fresh := SimTestKit.state(SimTestKit.world())
	assert_eq(fresh.boss_refill_wait, 0)
	assert_eq(fresh.boss_refill_credit, 0.0)
	assert_false(fresh.boss_rescue_used)
	assert_eq(fresh.boss_rescue_size, 0)
	assert_false(fresh.front_wiped)


## A whole fight with real attacks: casualties, the wait, the trickle and the reinforcement.
func _play(run_seed: int) -> Array:
	var o := {
		"units.units.0.damage": 0,
		"bosses.bosses.0.phases.0.strip_width": 9.0,
		"bosses.bosses.0.phases.0.hit_ratio": 0.25,
		"battle.boss_refill.rate": 0.1,
	}
	var w := SimWorld.new(RunConfig.new(run_seed), SimTestKit.registry(o))
	var input := SimInput.new()
	input.skip_to_boss = true
	input.army_field = 20
	input.army_reserve = 200
	w.step(input)
	input.clear_commands()
	var hashes := []
	var rescued_at := -1
	for k in 6000:
		input.lateral = 0.02 if (k / 90) % 2 == 0 else -0.02
		w.step(input)
		if rescued_at < 0 and w.boss.rescue_used:
			rescued_at = k
		if k % 200 == 0:
			hashes.append(w.state_hash())
		if w.phase == SimWorld.Phase.LOST:
			break
	hashes.append(w.state_hash())
	return [hashes, rescued_at, w.phase, w.boss.front_wiped, w.reserve_count]


func test_the_same_seed_and_inputs_replay_the_same_fight() -> void:
	var a := _play(7)
	var b := _play(7)
	assert_eq(a, b)
	assert_gt(a[1], 0, "the reinforcement came")
	assert_eq(a[2], SimWorld.Phase.LOST)
	assert_true(a[3], "lost with soldiers waiting")
	assert_gt(a[4], 0)


func test_the_debug_army_command_is_off_by_default_and_cleared_each_step() -> void:
	var input := SimInput.new()
	assert_eq(input.army_field, -1)
	assert_eq(input.army_reserve, -1)
	input.army_field = 30
	input.army_reserve = 300
	input.clear_commands()
	assert_eq(input.army_field, -1)
	assert_eq(input.army_reserve, -1)


func test_a_run_that_never_sends_the_debug_command_is_untouched_by_it() -> void:
	var plain := SimTestKit.world({}, RunConfig.Mode.BATTLE, 5, 20)
	var same := SimTestKit.world({}, RunConfig.Mode.BATTLE, 5, 20)
	var explicit := SimInput.new()
	explicit.army_field = -1
	explicit.army_reserve = -1
	for k in 600:
		plain.step(SimInput.new())
		same.step(explicit)
	assert_eq(plain.state_hash(), same.state_hash())
	assert_eq(plain.soldier_total, 21)


func test_the_debug_army_command_sets_the_field_and_the_reserve() -> void:
	var w := SimTestKit.world()
	var input := SimInput.new()
	input.army_field = 500
	input.army_reserve = 40
	w.step(input)
	assert_eq(w.soldier_count, 300, "at most a full field")
	assert_eq(w.reserve_count, 40)
	input.army_field = 30
	input.army_reserve = 0
	w.step(input)
	assert_eq(w.soldier_count, 30)
	assert_eq(w.reserve_count, 0)


func test_the_debug_army_command_starts_the_refill_and_the_reinforcement_afresh() -> void:
	var w := BossRefillKit.fight(30, 300)
	BossRefillKit.wipe(w)
	assert_true(w.boss.rescue_used)
	assert_gt(w.boss.refill_wait_left, 0.0)
	var input := BossRefillKit.safe()
	input.army_field = 300
	input.army_reserve = 40
	w.step(input)
	assert_false(w.boss.rescue_used, "the next emptied field is reinforced again")
	assert_eq(w.boss.rescue_size, 0)
	assert_eq(w.boss.refill_wait_left, 0.0)
	assert_eq(w.soldier_count, 300)
	assert_eq(w.reserve_count, 40)

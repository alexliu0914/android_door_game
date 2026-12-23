extends GutTest
## tools/compare_sim.sh is only worth something if its trace has every step, does not disturb the
## run it records, and its event digest notices any change to an event.

const TraceCli := preload("res://src/debug/trace_cli.gd")
const OUT := "user://test_trace.txt"
## The largest uint32: replay seeds come from the phone's clock, not from 1, 2, 3.
const BIG_SEED := 4294967295


func after_all() -> void:
	DirAccess.remove_absolute(OUT)


func _digest(rows: Array) -> String:
	var events := SimEventBuffer.new()
	for row: Array in rows:
		events.push(row[0], row[1], row[2], row[3], row[4])
	return TraceCli.event_digest(events)


func _untraced_hash(reg: DataRegistry, steps: int) -> int:
	var config := RunConfig.new(BIG_SEED, RunConfig.Mode.BATTLE, 0, "level_1")
	var world := SimWorld.new(config, reg)
	var bot := BotRunner.make_bot("mediocre", reg, BIG_SEED)
	var input := SimInput.new()
	for k in steps:
		bot.decide(world, input)
		world.step(input)
	return world.state_hash()


func test_a_trace_has_every_step_and_leaves_the_run_as_it_was() -> void:
	var reg := DataRegistry.load_dir()
	var out := FileAccess.open(OUT, FileAccess.WRITE)
	var summary: Dictionary = TraceCli.trace("mediocre", BIG_SEED, "level_1", reg, 3.0, out)
	out.close()
	var lines := FileAccess.get_file_as_string(OUT).strip_edges().split("\n")
	assert_eq(lines.size(), 182, "the header, the state before the first step and 3 s of steps")
	assert_eq(lines[0], "run mediocre 4294967295")
	for k in 181:
		assert_eq(lines[k + 1].get_slice(" ", 0), str(k))
	assert_eq(lines[181].get_slice(" ", 1), summary["final_hash"])
	assert_eq(summary["final_hash"], "%016x" % _untraced_hash(reg, 180))


func test_the_event_digest_notices_order_and_every_field() -> void:
	var hit: Array = [SimEventBuffer.Kind.ENEMY_HIT, 1.0, 2.0, 3.0, 4]
	var kill: Array = [SimEventBuffer.Kind.ENEMY_KILLED, 1.0, 2.0, 3.0, 4]
	var seen := {_digest([]): true, _digest([hit]): true, _digest([kill]): true}
	seen[_digest([hit, kill])] = true
	seen[_digest([kill, hit])] = true
	for field in range(1, 5):
		var changed := hit.duplicate()
		changed[field] = 5 if field == 4 else 5.0
		seen[_digest([changed])] = true
	assert_eq(seen.size(), 9, "all different")
	assert_eq(_digest([hit, kill]), _digest([hit, kill]), "the same events, the same digest")

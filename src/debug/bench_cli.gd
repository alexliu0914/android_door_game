extends SceneTree
## Headless entry point for tools/bench.sh (TEST_PLAN.md 5.2): runs the stress scenario and
## prints per-step time. Desktop numbers only compare before/after a change; they say nothing
## about the phone.
##
## Usage: godot --headless --script res://src/debug/bench_cli.gd [-- --steps=600 --warmup=60]

const DEFAULT_STEPS := 600
const DEFAULT_WARMUP := 60


func _initialize() -> void:
	var steps := DEFAULT_STEPS
	var warmup := DEFAULT_WARMUP
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--steps="):
			steps = int(arg.trim_prefix("--steps="))
		elif arg.begins_with("--warmup="):
			warmup = int(arg.trim_prefix("--warmup="))
	if steps <= 0 or warmup < 0:
		printerr(
			"usage: bench_cli.gd [-- --steps=N --warmup=N]  (N whole, steps >= 1, warmup >= 0)"
		)
		quit(2)
		return
	var registry := DataRegistry.load_dir()
	if not registry.is_valid():
		for error in registry.errors:
			printerr(error)
		quit(1)
		return
	_run(registry, steps, warmup)
	quit(0)


func _run(registry: DataRegistry, steps: int, warmup: int) -> void:
	var world := SimWorld.new(RunConfig.new(1, RunConfig.Mode.STRESS), registry)
	var input := SimInput.new()
	var events := SimEventBuffer.new()
	for k in warmup:
		world.step(input)
		events = world.drain_events(events)
	var times := PackedFloat64Array()
	var totals := PackedInt64Array([0, 0, 0])
	for k in steps:
		var t0 := Time.get_ticks_usec()
		world.step(input)
		times.append((Time.get_ticks_usec() - t0) / 1000.0)
		events = world.drain_events(events)
		totals[0] += world.soldier_count
		totals[1] += world.enemy_count
		totals[2] += world.projectile_count
	var stats := TimingStats.summarize(times)
	print(
		(
			"bench: stress scenario, %d steps after %d warm-up, Godot %s, %s build, %s"
			% [
				steps,
				warmup,
				Engine.get_version_info()["string"],
				"debug" if OS.is_debug_build() else "release",
				OS.get_processor_name(),
			]
		)
	)
	print(
		(
			"bench: average entities: %d soldiers, %d enemies, %d projectiles"
			% [totals[0] / steps, totals[1] / steps, totals[2] / steps]
		)
	)
	print(
		(
			"bench: step ms  median %.3f  p95 %.3f  mean %.3f  max %.3f"
			% [stats["median"], stats["p95"], stats["mean"], stats["max"]]
		)
	)
	print("bench: desktop numbers; phone budget is ARCHITECTURE.md section 9 (4 ms per step)")

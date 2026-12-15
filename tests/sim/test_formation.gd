extends GutTest
## Automatic formation (ARCHITECTURE.md 4.9, GAME_DESIGN 4.2): width and depth follow the
## soldier count, rows follow row_priority, and soldiers walk to new slots instead of jumping.
## Test data: lane 9 m, spacing 0.5 m, aspect 2, width ratio 0.8 (15 columns at most).

const GUARD := 1
const RIFLE := 0
const HEAVY := 2


func _state(n: int) -> SimState:
	var s := SimState.new(RunConfig.new(1, RunConfig.Mode.BATTLE, 0), SimTestKit.registry())
	ArmyOps.add_soldiers(s, RIFLE, n)
	return s


func _rows_and_width(w: SimWorld) -> Array:
	var rows := {}
	for z in w.soldier_z:
		rows[z] = rows.get(z, 0) + 1
	var widest := 0
	for z: float in rows:
		widest = maxi(widest, rows[z])
	return [rows.size(), widest]


func test_width_and_depth_follow_the_soldier_count() -> void:
	# [soldiers, rows, soldiers in the widest row]: aspect 2 means columns ~ sqrt(2n).
	var table := [[2, 1, 2], [8, 2, 4], [18, 3, 6], [50, 5, 10], [200, 14, 15], [300, 20, 15]]
	for row: Array in table:
		var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, int(row[0]) - 1)
		assert_eq(w.soldier_count, row[0])
		assert_eq(_rows_and_width(w), [row[1], row[2]], "%d soldiers" % row[0])


func test_a_full_row_stays_inside_the_width_limit() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 299)
	var xs := Array(w.soldier_x)
	var width: float = xs.max() - xs.min()
	assert_almost_eq(width, 14 * 0.5, 0.0001)
	assert_lte(width, 9.0 * 0.8)


func test_no_two_soldiers_share_a_slot() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 136)
	var seen := {}
	for i in w.soldier_count:
		var key := Vector2(snappedf(w.soldier_x[i], 0.001), snappedf(w.soldier_z[i], 0.001))
		assert_false(seen.has(key), "slot %s used twice" % key)
		seen[key] = true


func test_the_unfinished_last_row_is_centred() -> void:
	# 11 soldiers: 5 columns, so 5 + 5 + 1 and the lone soldier stands in the middle.
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 10)
	var rear_z: float = Array(w.soldier_z).max()
	var rear_x: Array[float] = []
	for i in w.soldier_count:
		if w.soldier_z[i] == rear_z:
			rear_x.append(w.soldier_x[i])
	assert_eq(rear_x, [0.0] as Array[float])


func test_rows_are_ordered_by_row_priority() -> void:
	var s := _state(0)
	ArmyOps.add_soldiers(s, RIFLE, 6)
	ArmyOps.add_soldiers(s, HEAVY, 6)
	ArmyOps.add_soldiers(s, GUARD, 4)
	var front := {GUARD: INF, RIFLE: INF, HEAVY: INF}
	var back := {GUARD: -INF, RIFLE: -INF, HEAVY: -INF}
	for i in s.soldiers.count:
		var type := s.soldiers.type_id[i]
		front[type] = minf(front[type], s.soldiers.pos_z[i])
		back[type] = maxf(back[type], s.soldiers.pos_z[i])
	assert_lte(back[GUARD], front[RIFLE], "guards (priority 1) stand in front of rifles (3)")
	assert_lte(back[RIFLE], front[HEAVY], "rifles stand in front of heavies (4)")
	assert_eq(front[GUARD], 0.0, "the first row is guards")


func test_new_soldiers_appear_on_their_slot() -> void:
	var s := _state(10)
	var first_new := s.soldiers.count
	ArmyOps.add_soldiers(s, RIFLE, 3)
	var so := s.soldiers
	for i in range(first_new, so.count):
		assert_eq(so.offset_x[i], so.slot_x[i])
		assert_eq(so.offset_z[i], so.slot_z[i])
		assert_eq(so.prev_x[i], so.pos_x[i], "no interpolation streak from elsewhere")
		assert_eq(so.prev_z[i], so.pos_z[i])


func test_losing_the_rearmost_soldier_moves_only_the_rear_row() -> void:
	# 40 soldiers: 4 rows of 9 and a rear row of 4; 39 keeps 9 columns, and the rear row of 3
	# re-centres.
	var s := _state(40)
	var so := s.soldiers
	var rear := 0
	for i in so.count:
		if so.slot_z[i] > so.slot_z[rear]:
			rear = i
	var rear_z := so.slot_z[rear]
	var before := {}
	for i in so.count:
		before[Vector2(so.slot_x[i], so.slot_z[i])] = true
	so.remove(rear)
	s.formation_dirty = true
	SquadSim.run(s, SimInput.new())
	assert_false(s.formation_dirty)
	for i in so.count:
		if so.slot_z[i] < rear_z:
			assert_true(before.has(Vector2(so.slot_x[i], so.slot_z[i])), "slot unchanged")


func test_soldiers_walk_to_new_slots_without_jumping() -> void:
	var s := _state(40)
	var so := s.soldiers
	so.remove(0)
	s.formation_dirty = true
	var reach := s.battle.formation_move_speed * SimState.DT
	var moved := false
	var idle := SimInput.new()
	for step in 120:
		SquadSim.run(s, idle)
		for i in so.count:
			var d := Vector2(so.pos_x[i] - so.prev_x[i], so.pos_z[i] - so.prev_z[i]).length()
			assert_lte(d, reach + 0.0001, "soldier %d jumped in step %d" % [i, step])
			moved = moved or d > 0.0
	assert_true(moved, "soldiers behind the gap should have walked")
	for i in so.count:
		assert_eq(so.offset_x[i], so.slot_x[i], "everyone arrived")
		assert_eq(so.offset_z[i], so.slot_z[i])


func test_lane_clamp_does_not_jitter_while_soldiers_walk() -> void:
	var s := _state(40)
	var so := s.soldiers
	var idle := SimInput.new()
	idle.lateral = 100.0
	SquadSim.run(s, idle)
	var at_wall := s.squad_x
	# Take someone from the middle of the formation, so slots (and offsets) shuffle.
	so.remove(5)
	s.formation_dirty = true
	for step in 60:
		SquadSim.run(s, idle)
		assert_almost_eq(s.squad_x, at_wall, 0.0001, "step %d" % step)


func test_soldiers_stay_in_the_lane_while_a_shrinking_formation_walks_in() -> void:
	# 200 soldiers are 15 columns wide. After losing most of them the slots are narrow at once,
	# but the outer soldiers still need a moment to walk in; pushing to the wall meanwhile must
	# not carry them past it.
	var s := _state(200)
	var push := SimInput.new()
	push.lateral = 100.0
	SquadSim.run(s, push)
	ArmyOps.remove_soldiers(s, 180)
	var half_lane := s.half_lane()
	for step in 60:
		SquadSim.run(s, push)
		var so := s.soldiers
		for i in so.count:
			var edge := absf(so.pos_x[i]) + s.unit_radius[so.type_id[i]]
			assert_lte(edge, half_lane + 0.0001, "step %d soldier %d outside the lane" % [step, i])

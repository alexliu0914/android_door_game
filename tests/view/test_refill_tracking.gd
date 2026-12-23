extends GutTest
## A newcomer's growing in follows the right soldier (PR #7 review, reworked for P4-A5 and P4-A6.1):
## in the boss fight the reserve arrives through ArmyOps.add_soldiers (BossRefill), and later
## removals swap-remove soldiers into other indices. ArmyRoster follows everybody by
## SoldierStore.ident, so the figures that grow in are exactly as many as arrived, a soldier keeps
## its figure when its index changes, and nobody who already stood starts over.

var _w: SimWorld
var _army: ArmyMapper
var _watch: ArmyWatch


func _setup(field: int) -> void:
	_attach(BossRefillKit.fight(field, 0))


func _attach(w: SimWorld) -> void:
	_w = w
	_army = ArmyMapper.new(ArmyRules.new(DataRegistry.load_dir()))
	_army.bind(w)
	_watch = ArmyWatch.new()
	_watch.start(_army)


## Draws one frame and checks it for jumps, lost soldiers and wrong counts.
func _draw(seconds: float = 0.0, cue: ArmyMapper.Cue = null) -> void:
	_army.update(_w, 1.0, seconds, 0.0, cue)
	_watch.check(_army, _w, seconds)
	assert_eq(_watch.problems, PackedStringArray())


## n soldiers of `type` arrive from the reserve, as BossRefill sends them.
func _arrive(n: int, type: int = 0) -> void:
	ArmyOps.add_soldiers(SimTestKit.state(_w), type, n)
	_draw()


## Fells the soldiers at `indices` and runs the cleanup pass alone.
func _kill(indices: Array, cue: ArmyMapper.Cue = null) -> void:
	var st := SimTestKit.state(_w)
	for i: int in indices:
		st.soldiers.hp[i] = 0.0
	CleanupSim.run(st)
	_draw(0.0, cue)


## Ids of the figures that still grow in.
func _growing() -> Array[int]:
	var out: Array[int] = []
	for slot in _army.figures.count:
		var h := _army.figures.slot_figure[slot]
		if _army.figures.age[h] < ArmyFrame.GROW_SECONDS:
			out.append(_army.figures.ids[h])
	return out


func test_arrivals_grow_in_as_many_as_the_rule_gives() -> void:
	_setup(20)
	assert_eq(_growing().size(), 0, "the first squad stands there")
	_arrive(5)
	assert_eq(_w.soldier_count, 25)
	assert_eq(_growing().size(), 5, "everybody is drawn up to 30")
	_attach(BossRefillKit.fight(100, 0))
	_arrive(30)
	assert_eq(_growing().size(), ArmyGrid.drawn_count(130) - ArmyGrid.drawn_count(100))


func test_the_fallen_of_the_boss_fight_leave_a_gap_and_nobody_grows_back() -> void:
	_setup(100)
	SimTestKit.state(_w).reserve_by_type[0] = 60
	_kill(range(60))
	assert_eq(_w.soldier_count, 40, "the reserve waits")
	assert_eq(_w.reserve_count, 60)
	assert_eq(_army.frame.standing, ArmyGrid.drawn_count(40))
	assert_eq(_growing().size(), 0)


func test_a_refill_on_the_spot_before_the_boss_keeps_the_figure_count() -> void:
	_attach(SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 39))
	SimTestKit.state(_w).reserve_by_type[0] = 50
	var before := _army.frame.standing
	_kill(range(9))
	assert_eq(_w.soldier_count, 40, "the reserve steps in at once")
	assert_eq(_army.frame.standing, before)
	var share := roundi(9.0 * before / 40.0)
	assert_between(_army.bodies.count, share - 3, share + 1, "the figures' share is seen to fall")
	assert_eq(_growing().size(), _army.bodies.count, "and each is replaced where it stood")


func test_arrivals_of_another_type_get_figures_of_their_own() -> void:
	_setup(40)
	_arrive(10, 1)
	var shares := _army.figures.per_type(_army.rules.types())
	assert_eq(shares[0] + shares[1], ArmyGrid.drawn_count(50))
	assert_eq(shares[1], roundi(ArmyGrid.drawn_count(50) * 0.2))


func test_a_removal_that_swaps_indices_moves_no_soldier_to_another_figure() -> void:
	_setup(20)
	_arrive(5)
	var figure_of := {}
	for i in _w.soldier_count:
		figure_of[_w.soldier_ident[i]] = _army.figures.slot_figure[_army.roster.link[i]]
	# The arrivals stand at the last indices; removing low indices swaps them down.
	_kill([0, 1])
	var same := 0
	for i in _w.soldier_count:
		var h := _army.figures.slot_figure[_army.roster.link[i]]
		same += int(figure_of[_w.soldier_ident[i]] == h)
	# The figures between the two gaps and the rim step up; the others keep their man.
	assert_gt(same, _w.soldier_count / 2)


func test_an_arrival_that_falls_stops_growing_and_the_rest_go_on() -> void:
	_setup(12)
	_arrive(8)
	_draw(0.1)
	var first := _growing()
	assert_eq(first.size(), 8)
	_kill([17, 18, 19])
	var left := _growing()
	assert_lt(left.size(), 8)
	for id in left:
		assert_has(first, id, "nobody starts over")
	for k in 6:
		_draw(0.1)
	assert_eq(_growing().size(), 0)


func test_the_emergency_reinforcement_marches_in_from_the_rear() -> void:
	_setup(30)
	SimTestKit.state(_w).reserve_by_type[0] = 300
	var cue := ArmyMapper.Cue.new()
	cue.rescue = true
	_kill(range(30), cue)
	assert_eq(_w.soldier_count, 90)
	assert_eq(_army.bodies.count, 30, "the old army goes down")
	var due := ArmyGrid.drawn_count(90)
	assert_eq(_growing().size(), due, "and all of the new one comes in")
	_draw(0.05)
	var f := _army.frame
	assert_gt(f.z[0], _army.figures.last_z[_army.figures.slot_figure[0]] + 1.0, "from behind")
	for k in 12:
		_draw(0.05)
	assert_almost_eq(f.z[0], _army.figures.last_z[_army.figures.slot_figure[0]], 0.01)
	assert_eq(f.size[due - 1], 1.0)

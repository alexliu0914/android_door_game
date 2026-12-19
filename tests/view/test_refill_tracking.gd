extends GutTest
## A newcomer's growing in follows the right soldier (PR #7 review, reworked for P4-A5): in the
## boss fight the reserve arrives through ArmyOps.add_soldiers (BossRefill), and later removals
## swap-remove soldiers into other indices. BossFeedback follows each arrival by its
## SoldierStore.ident, so the soldiers drawn small are exactly the arrivals still alive, wherever
## they now stand. Nothing here changes how many arrive or when: only which soldiers the view
## shrinks.

var _fx: BossFeedback
var _w: SimWorld


func _setup(field: int) -> void:
	_attach(BossRefillKit.fight(field, 0))


func _attach(w: SimWorld) -> void:
	_w = w
	_fx = BossFeedback.new()
	add_child_autofree(_fx)
	var nodes: Array[Node] = [BattleVfx.new(), SfxPlayer.new(), BattleCamera.new(), BossView.new()]
	for n in nodes:
		add_child_autofree(n)
	var soldiers := EntityRenderer.new()
	add_child_autofree(soldiers)
	soldiers.setup(BoxMesh.new(), Color.BLUE, SoldierStore.CAPACITY, 0.45, false)
	_fx.setup(
		nodes[0] as BattleVfx, nodes[1] as SfxPlayer, nodes[2], nodes[3] as BossView, soldiers
	)
	_fx.bind(_w)


## Hands the sim's events to the view the way BattleView does. Returns the arrivals: ident ->
## where each took its place.
func _feed() -> Dictionary:
	var ev := SimTestKit.drain(_w)
	var made := {}
	for e in ev.count:
		if ev.kind[e] == SimEventBuffer.Kind.SOLDIER_LANDED:
			_fx.arrived(ev.x[e], ev.z[e], int(ev.value[e]))
			made[int(ev.value[e])] = Vector2(ev.x[e], ev.z[e])
		else:
			_fx.on_event(ev.kind[e], ev.x[e], ev.z[e], ev.value[e], ev.ival[e])
	_fx.tick(0.0)
	return made


## n soldiers of `type` arrive from the reserve, as BossRefill sends them.
func _arrive(n: int, type: int = 0) -> Dictionary:
	ArmyOps.add_soldiers(SimTestKit.state(_w), type, n)
	return _feed()


## Fells the soldiers at `indices` and runs the cleanup pass alone.
func _kill(indices: Array) -> void:
	var st := SimTestKit.state(_w)
	for i: int in indices:
		st.soldiers.hp[i] = 0.0
	CleanupSim.run(st)
	_feed()


## The soldiers drawn small: ident -> index.
func _shrunk() -> Dictionary:
	var flash := PackedFloat32Array()
	flash.resize(SoldierStore.CAPACITY)
	var scales := PackedFloat32Array()
	scales.resize(SoldierStore.CAPACITY)
	var idents := _w.soldier_ident
	_fx.apply(flash, scales, idents)
	var out := {}
	for i in idents.size():
		if scales[i] < 1.0:
			out[idents[i]] = i
	return out


## Exactly the arrivals in `alive` are on the field once each and drawn small.
func _check(alive: Dictionary, tag: String) -> void:
	var idents := _w.soldier_ident
	var small := _shrunk()
	assert_eq(small.size(), alive.size(), tag + ": only the arrivals grow in")
	for id: int in alive:
		assert_eq(idents.count(id), 1, tag + ": arrival %d is on the field once" % id)
		assert_true(small.has(id), tag + ": arrival %d drawn small" % id)


func test_arrivals_grow_in_where_they_took_their_place() -> void:
	_setup(40)
	var made := _arrive(5)
	assert_eq(made.size(), 5)
	assert_eq(_w.soldier_count, 45)
	var idents := _w.soldier_ident
	var xs := _w.soldier_x
	var zs := _w.soldier_z
	for id: int in made:
		var at := idents.find(id)
		assert_eq(Vector2(xs[at], zs[at]), made[id], "where the event said")
	_check(made, "five arrivals")


func test_the_fallen_of_the_boss_fight_leave_a_gap_and_nobody_grows_back() -> void:
	_setup(100)
	SimTestKit.state(_w).reserve_by_type[0] = 60
	_kill(range(60))
	assert_eq(_w.soldier_count, 40, "the reserve waits")
	assert_eq(_w.reserve_count, 60)
	_check({}, "after the hit")


func test_arrivals_before_the_boss_do_not_grow_in() -> void:
	_attach(SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 39))
	var made := _arrive(5)
	assert_eq(made.size(), 5)
	assert_eq(_fx.refilling_count(), 0, "a gate's soldiers land with their own effect")


func test_arrivals_of_another_type() -> void:
	_setup(40)
	var made := _arrive(10, 1)
	var st := SimTestKit.state(_w)
	for id: int in made:
		assert_eq(st.soldiers.type_id[_w.soldier_ident.find(id)], 1, "a type-1 arrival")
	_check(made, "mixed types")


func test_a_later_removal_swaps_an_arrival_to_another_index() -> void:
	_setup(40)
	var made := _arrive(5)
	var before := _shrunk()
	# The arrivals stand at the last indices; removing low indices swaps them down.
	_kill([0, 1, 2, 3, 4])
	var after := _shrunk()
	assert_eq(after.keys(), before.keys(), "the same soldiers")
	assert_ne(after.values(), before.values(), "now at other indices")
	_check(made, "after the swap")


func test_an_arrival_that_falls_stops_growing_and_the_rest_go_on() -> void:
	_setup(40)
	var first := _arrive(10)
	_fx.tick(0.2)
	var fallen := []
	for id: int in first:
		if fallen.size() < 3:
			fallen.append(_w.soldier_ident.find(id))
	_kill(fallen + range(10, 30))
	var second := _arrive(5)
	var alive := {}
	for id: int in first:
		if _w.soldier_ident.has(id):
			alive[id] = true
	assert_eq(alive.size(), 7)
	for id: int in second:
		alive[id] = true
	_check(alive, "second batch")
	_fx.tick(0.31)
	_check(second, "the first batch is whole again, the second still grows")
	_fx.tick(0.25)
	assert_eq(_fx.refilling_count(), 0)
	assert_eq(_shrunk().size(), 0)


func test_the_emergency_reinforcement_grows_in_as_one() -> void:
	_setup(30)
	SimTestKit.state(_w).reserve_by_type[0] = 300
	_kill(range(30))
	assert_eq(_w.soldier_count, 90)
	assert_eq(_fx.refilling_count(), 90)
	assert_eq(_shrunk().size(), 90)

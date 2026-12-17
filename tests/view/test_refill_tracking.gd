extends GutTest
## A refill's growing back follows the right soldier (PR #7 review): CleanupSim refills fallen
## soldiers in place but later removals in the same pass, or in later steps, swap-remove soldiers
## into other indices. BossFeedback follows each refill by its SoldierStore.ident, so the soldiers
## drawn small are exactly the refills still alive, wherever they now stand. Nothing here changes
## how many are refilled or when: only which soldiers the view shrinks.

var _fx: BossFeedback
var _w: SimWorld
## Idents of the refills of the last kill, and where each was put.
var _refills := {}


func _world(field: int, reserve: Dictionary) -> SimWorld:
	var o := load("res://tests/sim/test_boss_smash.gd").overrides() as Dictionary
	o["bosses.bosses.0.first_cooldown"] = 60.0
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, field - 1)
	var input := SimTestKit.input(0.0, 0, true)
	input.skip_to_boss = true
	w.step(input)
	var st := SimTestKit.state(w)
	for type: int in reserve:
		st.reserve_by_type[type] = reserve[type]
	return w


func _feedback(w: SimWorld) -> BossFeedback:
	var fx := BossFeedback.new()
	add_child_autofree(fx)
	var nodes: Array[Node] = [BattleVfx.new(), SfxPlayer.new(), BattleCamera.new(), BossView.new()]
	for n in nodes:
		add_child_autofree(n)
	var soldiers := EntityRenderer.new()
	add_child_autofree(soldiers)
	soldiers.setup(BoxMesh.new(), Color.BLUE, SoldierStore.CAPACITY, 0.45, false)
	fx.setup(nodes[0] as BattleVfx, nodes[1] as SfxPlayer, nodes[2], nodes[3] as BossView, soldiers)
	fx.bind(w)
	return fx


## Fells the soldiers at `indices` and runs the cleanup pass alone, then hands its events to the
## view. Returns the refills: ident -> where the fallen soldier stood.
func _kill(indices: Array) -> Dictionary:
	var st := SimTestKit.state(_w)
	for i: int in indices:
		st.soldiers.hp[i] = 0.0
	CleanupSim.run(st)
	var ev := SimTestKit.drain(_w)
	var made := {}
	for e in ev.count:
		_fx.on_event(ev.kind[e], ev.x[e], ev.z[e], ev.value[e], ev.ival[e])
		if ev.kind[e] == SimEventBuffer.Kind.SOLDIER_KILLED and ev.value[e] > 0.0:
			made[int(ev.value[e])] = Vector2(ev.x[e], ev.z[e])
	_fx.tick(0.0)
	return made


## The soldiers drawn small: their idents.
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


## Every refill stands once on the field where the fallen one stood, and exactly the live
## refills in `alive` are drawn small.
func _check(made: Dictionary, alive: Dictionary, tag: String) -> void:
	var idents := _w.soldier_ident
	var xs := _w.soldier_x
	var zs := _w.soldier_z
	for id: int in made:
		var at := idents.find(id)
		assert_gte(at, 0, tag + ": refill %d is on the field" % id)
		assert_eq(idents.count(id), 1, tag + ": once")
		if at >= 0:
			assert_eq(Vector2(xs[at], zs[at]), made[id], tag + ": where the fallen one stood")
	assert_eq(_shrunk().keys().size(), alive.size(), tag + ": only the refills grow back")
	for id: int in alive:
		assert_true(_shrunk().has(id), tag + ": refill %d drawn small" % id)


func _setup(field: int, reserve: Dictionary) -> void:
	_w = _world(field, reserve)
	_fx = _feedback(_w)


func test_100_soldiers_5_in_reserve_60_fall() -> void:
	_setup(100, {0: 5})
	var made := _kill(range(60))
	assert_eq(made.size(), 5)
	assert_eq(_w.soldier_count, 45, "40 survivors + 5 refills")
	# The pass runs from the back, so the reserve went to indices 59-55; those indices no longer
	# exist, which is how the review's index-based version lost every refill.
	assert_lt(_w.soldier_count, 55)
	_check(made, made, "reserve 5")


func test_enough_reserve() -> void:
	_setup(100, {0: 100})
	var made := _kill(range(60))
	assert_eq(made.size(), 60)
	assert_eq(_w.soldier_count, 100)
	assert_eq(_w.reserve_count, 40)
	_check(made, made, "enough reserve")


func test_no_reserve_at_all() -> void:
	_setup(100, {})
	var made := _kill(range(60))
	assert_eq(made.size(), 0)
	assert_eq(_w.soldier_count, 40, "the formation just shrinks")
	_check(made, made, "no reserve")


func test_reserve_running_out_exactly() -> void:
	_setup(100, {0: 60})
	var made := _kill(range(60))
	assert_eq(made.size(), 60)
	assert_eq(_w.reserve_count, 0)
	assert_eq(_w.soldier_count, 100)
	_check(made, made, "exactly enough")


func test_scattered_deaths() -> void:
	_setup(100, {0: 10})
	var made := _kill(range(0, 100, 3))
	assert_eq(made.size(), 10)
	assert_eq(_w.soldier_count, 100 - 34 + 10)
	_check(made, made, "scattered")


func test_refills_of_another_type() -> void:
	_setup(100, {1: 10})
	var made := _kill(range(30))
	assert_eq(made.size(), 10)
	var st := SimTestKit.state(_w)
	for id: int in made:
		var at := _w.soldier_ident.find(id)
		assert_eq(st.soldiers.type_id[at], 1, "a type-1 refill")
	_check(made, made, "mixed types")


func test_a_later_removal_swaps_a_refill_to_another_index() -> void:
	_setup(100, {0: 5})
	var made := _kill(range(55, 60) + range(60, 100))
	assert_eq(made.size(), 5)
	var before := _shrunk()
	# The refills now stand at 55-59, the last indices; removing low indices swaps them down.
	var moved := _kill([0, 1, 2, 3, 4])
	assert_eq(moved.size(), 0)
	var after := _shrunk()
	assert_eq(after.keys(), before.keys(), "the same soldiers")
	assert_ne(after.values(), before.values(), "now at other indices")
	_check(made, made, "after the swap")


func test_more_deaths_and_swaps_while_they_grow_back() -> void:
	_setup(100, {0: 20})
	var first := _kill(range(10))
	_fx.tick(0.2)
	# Some of the first refills fall again (no reserve left for them after the second batch),
	# others are swapped around.
	var st := SimTestKit.state(_w)
	st.reserve_by_type[0] = 5
	var fallen := []
	for id: int in first:
		if fallen.size() < 3:
			fallen.append(_w.soldier_ident.find(id))
	var second := _kill(fallen + range(50, 70))
	var alive := {}
	for id: int in first:
		if _w.soldier_ident.has(id):
			alive[id] = true
	for id: int in second:
		alive[id] = true
	assert_eq(second.size(), 5)
	_check(second, alive, "second batch")
	_fx.tick(0.31)
	_check(second, second, "the first batch is whole again, the second still grows")
	_fx.tick(0.25)
	assert_eq(_fx.refilling_count(), 0)
	assert_eq(_shrunk().size(), 0)

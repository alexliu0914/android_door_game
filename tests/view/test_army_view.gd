extends GutTest
## What the drawn soldiers do (P4-A6.1): clips by state, steps that shots and joiners never reset, a
## clock that stands still with the game, one fall per figure, and shots that leave the drawn guns.

const DT := SimWorld.DT
const CLIP := SoldierModel.Clip

var _view: ArmyView
var _vfx: BattleVfx


func before_each() -> void:
	_vfx = BattleVfx.new()
	add_child_autofree(_vfx)
	_view = ArmyView.new()
	add_child_autofree(_view)
	_view.setup(DataRegistry.load_dir(), _vfx)


func _world(n: int, stands: bool = false) -> SimWorld:
	var o := {"units.units.0.damage": 0, "battle.arena.lane_width": 9.0}
	o["battle.arena.scroll_speed"] = 0.0 if stands else 5.0
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, n - 1)
	_view.bind(w)
	return w


## One step of the sim and one frame; `shots` as SHOT_FIRED entries (x, z, type).
func _frame(w: SimWorld, shots: Array[Vector3] = [], lateral: float = 0.0) -> void:
	w.step(SimTestKit.input(lateral, 0, true))
	SimTestKit.drain(w)
	var events := SimEventBuffer.new()
	for s in shots:
		events.push(SimEventBuffer.Kind.SHOT_FIRED, s.x, s.y, 0.0, int(s.z))
	_view.take(w, events)
	_view.render(w, 1.0, DT)


func test_clips_follow_what_the_army_does() -> void:
	var w := _world(5)
	_frame(w)
	assert_eq(_view.renderer.clip(), CLIP.RUN, "the road rolls, nobody has fired")
	_frame(w, [Vector3(0.0, 0.4, 0)])
	assert_eq(_view.renderer.clip(), CLIP.RUN_AIM)
	for k in 45:
		_frame(w)
	assert_eq(_view.renderer.clip(), CLIP.RUN, "no shots any more")
	w = _world(5, true)
	_frame(w)
	assert_eq(_view.renderer.clip(), CLIP.IDLE)
	_frame(w, [Vector3(0.0, 0.4, 0)])
	assert_eq(_view.renderer.clip(), CLIP.AIM)
	_frame(w, [Vector3(0.0, 0.4, 0)], 0.1)
	assert_eq(_view.renderer.clip(), CLIP.RUN_AIM, "it runs while it dodges")
	for k in 20:
		_frame(w, [Vector3(0.0, 0.4, 0)])
	assert_eq(_view.renderer.clip(), CLIP.AIM, "and stands again")


func test_shooting_never_resets_a_step_and_nobody_marches_in_time() -> void:
	var w := _world(100)
	_frame(w, [Vector3.ZERO])
	var spread := {}
	for i in _view.mapper.frame.standing:
		spread[floori(_view.phase_of(i) * 10.0)] = true
	assert_eq(spread.size(), 10, "phases all over the cycle")
	for k in 120:
		var before := _view.phase_of(7)
		var shots: Array[Vector3] = []
		if k % 3 == 0:
			shots.append(Vector3(w.soldier_x[7], w.soldier_z[7], 0))
		_frame(w, shots)
		var went := fposmod(_view.phase_of(7) - before, 1.0)
		var cycle := (load(SoldierModel.STANDARD) as SoldierModel).seconds(CLIP.RUN_AIM)
		var due := DT * 1.4 / cycle
		assert_almost_eq(went, due, due * (ArmyView.PACE_SPREAD + 0.01), "frame %d" % k)


func test_everything_stands_still_with_the_game_and_goes_on_from_there() -> void:
	var w := _world(40)
	for k in 10:
		_frame(w, [Vector3(w.soldier_x[k], w.soldier_z[k], 0)])
	var st := SimTestKit.state(w)
	for i in 6:
		st.soldiers.hp[i] = 0.0
	_frame(w)
	var before := _view.renderer.multimesh.buffer
	for k in 5:
		_view.render(w, 1.0, 0.5)
	assert_true(_view.renderer.multimesh.buffer == before, "a held frame, however long")
	var phase := _view.phase_of(0)
	_frame(w)
	assert_lt(fposmod(_view.phase_of(0) - phase, 1.0), 0.1, "no jump when it goes on")


func test_a_hit_soldier_keeps_running_and_recovers() -> void:
	var w := _world(300)
	_frame(w)
	var h := _view.mapper.figures.slot_figure[0]
	_view.mapper.figures.hit[h] = 0.0
	_frame(w)
	_frame(w)
	var at := SoldierRenderer.COLOR_AT + 2
	assert_lt(_view.renderer.multimesh.buffer[at], 0.0, "negative weight: the legs keep the loop")
	for k in 30:
		_frame(w)
	assert_eq(_view.renderer.multimesh.buffer[at], 0.0, "over")


func test_each_figure_falls_once_and_lies_still_at_the_end_of_the_clip() -> void:
	var w := _world(60)
	_frame(w)
	var seen := {}
	var st := SimTestKit.state(w)
	for volley in 10:
		for i in 5:
			st.soldiers.hp[i] = 0.0
		for k in 5:
			_frame(w)
			var bodies := _view.mapper.bodies
			var ids := {}
			for b in bodies.count:
				assert_false(ids.has(bodies.id[b]), "one body each")
				ids[bodies.id[b]] = true
				seen[bodies.id[b]] = true
			for i in _view.mapper.frame.standing:
				assert_false(seen.has(_view.mapper.frame.id[i]), "the dead do not stand up")
	assert_gt(seen.size(), 20)
	var weight := SoldierRenderer.once_weight(CLIP.DEFEAT, 24.0, 24.0)
	assert_eq(weight, 1.0, "stays down")


func test_the_dead_lie_still_when_the_run_is_lost_on_the_road() -> void:
	var w := _world(6)
	_frame(w)
	var st := SimTestKit.state(w)
	for i in 6:
		st.soldiers.hp[i] = 0.0
	_frame(w)
	assert_eq(w.phase, SimWorld.Phase.LOST)
	var bodies := _view.mapper.bodies
	assert_eq(bodies.count, 6)
	var z := bodies.z[0]
	for k in 20:
		_view.render(w, 1.0, DT)
	assert_eq(bodies.z[0], z, "the road has stopped")
	assert_gt(bodies.time[0], 0.3, "but they go on falling")


func test_shots_kick_and_flash_at_the_drawn_guns() -> void:
	var w := _world(300)
	_frame(w)
	_vfx.update(1.0)
	var shots: Array[Vector3] = []
	for i in w.soldier_count:
		shots.append(Vector3(w.soldier_x[i], w.soldier_z[i], 0))
	_frame(w, shots)
	_vfx.update(0.001)
	assert_eq(_vfx.live_count(), BattleVfx.MUZZLE_PER_FRAME, "capped")
	var kicked := 0
	for i in _view.mapper.frame.standing:
		kicked += int(_view.mapper.frame.kick[i] == 1.0)
	assert_gt(kicked, 135, "nearly every figure stands for somebody who fired")
	_vfx.update(1.0)
	var x := w.soldier_x[10]
	var z := w.soldier_z[10]
	_frame(w, [Vector3(x, z, 0), Vector3(x, z, 0), Vector3(x, z, 0)])
	_vfx.update(0.001)
	assert_eq(_vfx.live_count(), 1, "one gun, one flash for all its soldiers")


func test_bullets_come_out_of_the_front_guns_and_keep_their_path() -> void:
	var w := _world(200)
	_frame(w)
	var line := _view.gun_line
	var muzzle_z := line.line_at(0.0)
	assert_between(muzzle_z, -1.2, 0.0, "just ahead of the front row")
	assert_gt(line.line_at(3.0), line.line_at(0.0), "the line bends back with the round army")
	var buf := PackedFloat32Array()
	buf.resize(EntityRenderer.STRIDE)
	for entry: Array in [[muzzle_z + 0.5, 0.0], [muzzle_z - 0.4, 1.0], [muzzle_z - 3.0, 1.0]]:
		buf.fill(0.0)
		buf[0] = 1.0
		buf[5] = 1.0
		buf[10] = 1.0
		buf[3] = 0.1
		buf[11] = entry[0]
		line.place(buf, 0, 0.3)
		assert_almost_eq(buf[0], entry[1], 0.01, "hidden in the army, in sight past the guns")
		assert_almost_eq(buf[3], 0.1, GunLine.MOST_ASIDE)
		assert_almost_eq(buf[11], entry[0], 1e-5, "never moved along the lane")
	assert_almost_eq(buf[3], 0.1, 1e-6, "on its true path from there on")


func test_a_shotgun_shot_kicks_a_shotgunner() -> void:
	var w := _world(40)
	ArmyOps.add_soldiers(SimTestKit.state(w), 1, 20)
	for k in 60:
		_frame(w)
	var frame := _view.mapper.frame
	var at := w.soldier_type.find(1)
	_frame(w, [Vector3(w.soldier_x[at], w.soldier_z[at], 1)])
	var kicked := []
	for i in frame.standing:
		if frame.kick[i] == 1.0:
			kicked.append(frame.kind[i])
	assert_eq(kicked, [1])


func test_a_flash_stays_on_its_gun_while_the_squad_dodges() -> void:
	var w := _world(1)
	_frame(w)
	_vfx.update(1.0)
	_frame(w, [Vector3(w.soldier_x[0], w.soldier_z[0], 0)])
	_vfx.update(0.001)
	var pool := _vfx.get_child(0) as PopPool
	var slot := _live_slot(pool)
	var aside := pool.multimesh.buffer[slot * PopPool.STRIDE + 3] - _view.mapper.frame.x[0]
	for k in 3:
		_frame(w, [], 0.3)
		_vfx.update(DT)
	var now := pool.multimesh.buffer[slot * PopPool.STRIDE + 3] - _view.mapper.frame.x[0]
	assert_almost_eq(now, aside, 0.02)


func _live_slot(pool: PopPool) -> int:
	for k in pool.multimesh.instance_count:
		if pool.multimesh.buffer[k * PopPool.STRIDE + 5] > 0.0:
			return k
	return -1

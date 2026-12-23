extends "res://prototypes/infantry/r5/r5_menu_base.gd"
## The R5 preview's menu: what the choices are. Where it lies on the screen is r5_preview.gd's.

## Something that is not the stage's business: "cases", "compare", "soak", "table", "old", and
## "road" when something comes down the road the menu lies on.
signal asked(what: StringName)

const Models := preload("res://prototypes/infantry/r5/r5_stage_models.gd")
const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Scenarios := preload("res://prototypes/infantry/r5/r5_scenarios.gd")
const Stage := preload("res://prototypes/infantry/r5/r5_stage.gd")
const Troops := preload("res://prototypes/infantry/r5/r5_stage_troops.gd")
const CameraPlan := preload("res://prototypes/infantry/r5/r5_camera.gd")

const TABS: Array[String] = ["軍團", "動畫", "鏡頭", "環境", "情境", "測試"]
const COUNTS: Array[int] = [1, 10, 30, 50, 100, 150, 200, 300]
const STEP_RATES: Array[float] = [1.0, 1.2, 1.4, 1.7, 2.27]
## Scenarios with something coming down the road.
const ON_THE_ROAD: Array[StringName] = [&"boss_charge", &"boss_jump", &"gate"]
const MSAA: Array[Viewport.MSAA] = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X]

var _stage: Stage
var _factor_note: Label
var _replay: Button


func setup(stage: Stage) -> void:
	_stage = stage
	_make_tabs(TABS)
	_build_army(_pages[0])
	_build_anim(_pages[1])
	_build_camera(_pages[2])
	_build_scenery(_pages[3])
	_build_scenarios(_pages[4])
	_build_tests(_pages[5])
	_let_drags_through()
	open_tab(0)


func refresh() -> void:
	super()
	var at := _stage.plan.plan
	if _stage.plan.mode == Rules.Mode.C4:
		_factor_note.text = Kit.plain(
			(
				"要求 +%d%%　→　實際 +%d%%　（這個人數最高 +%d%%，受跑道寬度限制）"
				% [_percent(at.requested), _percent(at.applied), _percent(at.reachable)]
			)
		)
	else:
		_factor_note.text = Kit.plain("俯角、放大與間距只屬於 C4：點任何一項就會切到 C4 近鏡頭。")
	_replay.disabled = _stage.scenario == null


func _percent(factor: float) -> int:
	return roundi((factor - 1.0) * 100.0)


func _build_army(page: VBoxContainer) -> void:
	var s := _stage
	var buttons := _choices(
		page,
		"模型",
		Models.LABELS,
		func() -> int: return s.model,
		func(i: int) -> void: s.set_model(i as Models.Model)
	)
	var lines := PackedStringArray()
	for model: Models.Model in [Models.Model.LITE, Models.Model.STANDARD]:
		if not s.models.has(model):
			buttons[model].disabled = true
			buttons[model].text = "%s (缺檔)" % Models.LABELS[model]
			lines.append(s.models.problem(model))
	if not lines.is_empty():
		page.add_child(Kit.note("\n".join(lines)))
	_choices(
		page,
		"人數",
		_names(COUNTS, "%d"),
		func() -> int: return COUNTS.find(s.army.real_count()),
		func(i: int) -> void: s.set_count(COUNTS[i])
	)
	_choices(
		page,
		"顯示",
		["Baseline 全畫", "C2 舊鏡頭", "C4 近鏡頭"],
		func() -> int: return s.army.mode(),
		func(i: int) -> void: s.set_mode(i as Rules.Mode)
	)
	_build_strength(page)


func _build_strength(page: VBoxContainer) -> void:
	var s := _stage
	var row := _row(page, "兵力")
	_press(row, "減少 10", func() -> void: s.lose(10))
	_press(row, "增加 10", func() -> void: s.set_count(mini(s.army.real_count() + 10, 300)))
	_switch(
		row,
		"快速擴編",
		func() -> bool: return s.growing,
		func(on: bool) -> void:
			s.growing = on
			s.losing = false
	)
	_switch(
		row,
		"連續陣亡",
		func() -> bool: return s.losing,
		func(on: bool) -> void:
			s.losing = on
			s.growing = false
	)
	for button: Button in row.find_children("*", "Button", true, false):
		button.add_theme_font_size_override("font_size", Kit.SMALL_FONT_SIZE)


func _build_anim(page: VBoxContainer) -> void:
	var s := _stage
	_choices(
		page,
		"動畫",
		["Idle", "Run", "Shoot", "RunShoot", "Hit", "Defeat"],
		func() -> int: return s.anim,
		func(i: int) -> void: s.set_anim(i as Troops.Anim)
	)
	_choices(
		page,
		"射擊",
		["不同步（各打各的）", "同步齊射"],
		func() -> int: return int(s.volleys),
		func(i: int) -> void: s.set_volleys(i == 1)
	)
	_choices(
		page,
		"步頻",
		_names(STEP_RATES, "×%.1f"),
		func() -> int: return STEP_RATES.find(s.troops.step_rate),
		func(i: int) -> void: s.troops.step_rate = STEP_RATES[i]
	)
	page.add_child(Kit.note("步頻 ×1.0 腳步最慢、會滑步；×2.3 腳掌完全貼地但像快轉。預設 ×1.4 折衷。"))
	var row := _row(page, "播放")
	_switch(
		row,
		"動畫",
		func() -> bool: return s.animated,
		func(on: bool) -> void:
			s.animated = on
			s.set_effects()
	)
	_switch(
		row,
		"影格內插",
		func() -> bool: return s.between_frames,
		func(on: bool) -> void:
			s.between_frames = on
			s.set_effects()
	)


func _build_camera(page: VBoxContainer) -> void:
	var s := _stage
	_choices(
		page,
		"俯角",
		_names(CameraPlan.C4_PITCHES, "%d 度"),
		_only_in_c4(func() -> int: return CameraPlan.C4_PITCHES.find(s.plan.pitch)),
		_to_c4(func(i: int) -> void: s.plan.pitch = CameraPlan.C4_PITCHES[i])
	)
	var factors: Array[String] = []
	for factor in CameraPlan.C4_FACTORS:
		factors.append("+%d%%" % _percent(factor))
	_choices(
		page,
		"放大",
		factors,
		_only_in_c4(func() -> int: return CameraPlan.C4_FACTORS.find(s.plan.factor)),
		_to_c4(func(i: int) -> void: s.plan.factor = CameraPlan.C4_FACTORS[i])
	)
	_factor_note = Kit.note("")
	page.add_child(_factor_note)
	_choices(
		page,
		"間距",
		_names(Rules.C4_SPREADS, "×%.2f"),
		_only_in_c4(func() -> int: return Rules.C4_SPREADS.find(s.plan.spread_at_30)),
		_to_c4(func(i: int) -> void: s.set_spread(Rules.C4_SPREADS[i]))
	)
	_choices(
		page,
		"視角",
		["遊戲", "正面", "側面", "背面"],
		func() -> int: return s.view,
		func(i: int) -> void: s.view = i as Stage.View
	)


## Nothing is lit in the other modes, which have the game's own camera.
func _only_in_c4(chosen: Callable) -> Callable:
	return func() -> int: return chosen.call() if _stage.plan.mode == Rules.Mode.C4 else -1


## A choice of C4's camera shows C4, or the tap would do nothing one could see.
func _to_c4(pick: Callable) -> Callable:
	return func(i: int) -> void:
		pick.call(i)
		_stage.set_mode(Rules.Mode.C4)


func _build_scenery(page: VBoxContainer) -> void:
	var s := _stage
	_choices(
		page,
		"跑道",
		["正式跑道", "海島跑道"],
		func() -> int: return s.env,
		func(i: int) -> void: s.set_env(i as Stage.Env)
	)
	_build_effects(page)
	_choices(
		page,
		"貼圖",
		["1024", "512"],
		func() -> int: return int(s.half_textures),
		func(i: int) -> void:
			s.half_textures = i == 1
			s.set_effects()
	)
	_choices(
		page,
		"反鋸齒",
		["關（同正式遊戲）", "MSAA 2×", "MSAA 4×"],
		func() -> int: return MSAA.find(get_viewport().msaa_3d) if is_inside_tree() else 0,
		func(i: int) -> void: get_viewport().msaa_3d = MSAA[i]
	)


func _build_effects(page: VBoxContainer) -> void:
	var s := _stage
	var row := _row(page, "效果")
	_switch(
		row,
		"接觸陰影",
		func() -> bool: return s.troops.shadow,
		func(on: bool) -> void: s.troops.shadow = on
	)
	_switch(
		row, "射擊", func() -> bool: return s.bullets_on, func(on: bool) -> void: s.bullets_on = on
	)
	_switch(
		row,
		"預警",
		func() -> bool: return s.acts.warnings_on,
		func(on: bool) -> void: s.acts.warnings_on = on
	)
	row = _row(page, "")
	_switch(
		row,
		"碰撞顯示",
		func() -> bool: return s.overlay.visible,
		func(on: bool) -> void: s.overlay.visible = on
	)
	_switch(
		row,
		"法線貼圖",
		func() -> bool: return s.normal_map,
		func(on: bool) -> void:
			s.normal_map = on
			s.set_effects()
	)
	_switch(
		row,
		"忙碌場面",
		func() -> bool: return s.acts.busy,
		func(on: bool) -> void:
			if on:
				s.acts.start_busy()
				asked.emit(&"road")
			else:
				s.acts.clear()
	)


func _build_scenarios(page: VBoxContainer) -> void:
	var s := _stage
	var row := _row(page, "現在")
	_press(row, "Boss 衝撞", _play.bind(&"boss_charge", true))
	_press(row, "Boss 跳砸", _play.bind(&"boss_jump", true))
	_press(row, "數字門", _play.bind(&"gate", true))
	row = _row(page, "")
	_replay = _press(row, "重播情境", func() -> void: _play(s.scenario.id))
	_press(row, "重新開始", s.restart)
	var grid := GridContainer.new()
	grid.columns = 3
	page.add_child(grid)
	var titles: Array[String] = []
	for id in Scenarios.IDS:
		titles.append(Scenarios.TITLES[id])
	var buttons: Array[Button] = []
	for i in titles.size():
		var button := Kit.button(titles[i], true)
		button.add_theme_font_size_override("font_size", Kit.SMALL_FONT_SIZE)
		button.pressed.connect(_do.bind(_play.bind(Scenarios.IDS[i])))
		grid.add_child(button)
		buttons.append(button)
	var chosen := func() -> int: return Scenarios.IDS.find(s.scenario.id) if s.is_playing() else -1
	_rows.append([buttons, chosen])


func _play(id: StringName, live: bool = false) -> void:
	_stage.play(id, live)
	if id in ON_THE_ROAD:
		asked.emit(&"road")


func _build_tests(page: VBoxContainer) -> void:
	var row := _row(page, "")
	_press(row, "效能測試（約 3 分）", asked.emit.bind(&"cases"))
	_press(row, "動畫／環境對照（約 2 分）", asked.emit.bind(&"compare"))
	row = _row(page, "")
	_press(row, "五分鐘耐久", asked.emit.bind(&"soak"))
	_press(row, "上次結果", asked.emit.bind(&"table"))
	page.add_child(Kit.note("測試時請不要觸碰畫面、不要接充電器。沒有限制 FPS：垂直同步開啟，最高就是螢幕的更新率。結果會列成一張表，截圖即可。"))
	row = _row(page, "")
	_press(row, "開啟舊版 R1 / R2 原型", asked.emit.bind(&"old"))

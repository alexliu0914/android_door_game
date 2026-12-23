extends Node3D
## The R5 art prototype on the phone (P4-A6.0-R5-3): the stage, the thumb that slides the squad,
## and the panels over it. Everything on screen belongs here; what happens in the world is
## r5_stage.gd's. The app needs no network and no permission and saves nothing but the reports of
## its performance tests.

const Cases := preload("res://prototypes/infantry/r5/r5_perf_cases.gd")
const Hud := preload("res://prototypes/infantry/r5/r5_hud.gd")
const Kit := preload("res://prototypes/infantry/r5/r5_menu_kit.gd")
const Menu := preload("res://prototypes/infantry/r5/r5_menu.gd")
const Perf := preload("res://prototypes/infantry/r5/r5_perf.gd")
const Stage := preload("res://prototypes/infantry/r5/r5_stage.gd")
const Table := preload("res://prototypes/infantry/r5/r5_perf_table.gd")
const OLD_SCENE := "res://prototypes/infantry/infantry_preview.tscn"
const SIDE := 20
## Height of the main bar's lower edge above the screen's: the system's swipe area on a phone
## without buttons (16 dp). The app hides the system's bars, so no inset tells of it.
const GESTURE := 48
## Free width in the middle of the main bar: there the army's last men stand.
const BAR_GAP := 300.0
## The open menu's lower edge, as a share of the screen: as low as it can be without covering a
## soldier (300 men in C4 begin here), so the thumb reaches it and the army is seen to change.
## It covers empty road and closes by itself when something comes down there.
const MENU_BOTTOM := 0.612
## Share of the screen the menu's page may take; what is longer scrolls.
const MENU_SHARE := 0.26
const MENU_REFRESH := 0.5
## A touch counts as a tap while it is shorter than this and stays within these pixels.
const TAP_SECONDS := 0.3
const TAP_REACH := 20.0
## As the game, or the performance targets would be measured under other terms. The menu has 2x.
const START_MSAA := Viewport.MSAA_DISABLED

## True when somebody else calls the stage's step(): the capture tool and the tests.
var manual: bool = false

var _stage: Stage
var _input: InputAdapter
var _layer: CanvasLayer
var _screen: Control
var _top: VBoxContainer
var _bar: HBoxContainer
var _menu_button: Button
var _hud_button: Button
var _menu: Menu
var _hud: Hud
var _perf: Perf
var _halt: Button
var _status: Label
var _table: Table
var _old: Node
var _old_layer: CanvasLayer
var _msaa_before_old: Viewport.MSAA = START_MSAA
var _since_refresh: float = 0.0
## Where and when the finger went down while everything was hidden; time 0 is no tap.
var _tap_at := Vector2.ZERO
var _tap_msec: int = 0


func _ready() -> void:
	get_tree().quit_on_go_back = false
	get_viewport().msaa_3d = START_MSAA
	_stage = Stage.new()
	_stage.name = "Stage"
	add_child(_stage)
	_new_input()
	_perf = Perf.new()
	add_child(_perf)
	_perf.progressed.connect(_show_status)
	_perf.finished.connect(_on_perf_finished)
	_build_panels()
	get_viewport().size_changed.connect(_fit_screen)
	_fit_screen()


func _exit_tree() -> void:
	get_tree().quit_on_go_back = true


func _notification(what: int) -> void:
	# Android may announce the start of the app before anything is built.
	if not is_node_ready():
		return
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if not go_back():
				get_tree().quit()
		NOTIFICATION_APPLICATION_PAUSED:
			_perf.pause()
		NOTIFICATION_APPLICATION_RESUMED:
			# The finger may have left the screen while the app was away.
			_new_input()
			_hud.forget()
			_perf.resume()


## With everything hidden a short tap brings the panels back. A drag steers the squad as always,
## so it can be filmed without them.
func _unhandled_input(event: InputEvent) -> void:
	if _layer.visible or _old != null:
		_tap_msec = 0
		return
	var touch := event as InputEventScreenTouch
	var click := event as InputEventMouseButton
	if touch == null and click == null:
		return
	var at := touch.position if touch != null else click.position
	if touch.pressed if touch != null else click.pressed:
		_tap_at = at
		_tap_msec = Time.get_ticks_msec()
		return
	var held := (Time.get_ticks_msec() - _tap_msec) / 1000.0
	if _tap_msec > 0 and held < TAP_SECONDS and at.distance_to(_tap_at) < TAP_REACH:
		set_ui_visible(true)
	_tap_msec = 0


func _process(delta: float) -> void:
	if manual or _old != null:
		return
	_input.drag_scale = _stage.drag_scale()
	var lateral := _input.consume_lateral_delta(delta)
	var held := _perf.is_running() or _table.visible
	_stage.step(delta, 0.0 if held else lateral)
	_hud.tick(delta)
	_since_refresh += delta
	if _menu.visible and _since_refresh >= MENU_REFRESH:
		_since_refresh = 0.0
		_menu.refresh()


func stage() -> Stage:
	return _stage


func menu() -> Menu:
	return _menu


func hud() -> Hud:
	return _hud


func perf() -> Perf:
	return _perf


func table() -> Table:
	return _table


func set_ui_visible(on: bool) -> void:
	_layer.visible = on


func ui_visible() -> bool:
	return _layer.visible


func open_menu(on: bool) -> void:
	_menu.visible = on
	_menu_button.set_pressed_no_signal(on)
	_menu.refresh()


func show_hud(on: bool) -> void:
	_hud.visible = on
	_hud_button.set_pressed_no_signal(on)


func show_report(report: Dictionary) -> void:
	var view := get_viewport()
	_table.show_report(report, _perf.saved_to, UiKit.safe_top(view), _bottom_margin())
	_table.visible = true
	set_ui_visible(true)


## One step back: the result table, a running test, the old prototype, the menu. False when there
## is nothing left to close.
func go_back() -> bool:
	if _table.visible:
		_table.visible = false
	elif _perf.is_running():
		_perf.stop()
	elif _old != null:
		_close_old()
	elif not _layer.visible:
		set_ui_visible(true)
	elif _menu.visible:
		open_menu(false)
	else:
		return false
	return true


# --- panels --------------------------------------------------------------------------------------


## The numbers over the sky, the main bar at the lower edge, and the menu between the two.
func _build_panels() -> void:
	_layer = CanvasLayer.new()
	add_child(_layer)
	_screen = Control.new()
	_screen.theme = Kit.theme()
	_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_screen)
	_top = VBoxContainer.new()
	_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(_top)
	_build_bar()
	_menu = Menu.new()
	_menu.visible = false
	_screen.add_child(_menu)
	_menu.setup(_stage)
	_menu.asked.connect(_on_menu_asked)
	_menu.anchor_right = 1.0
	_menu.anchor_top = MENU_BOTTOM
	_menu.anchor_bottom = MENU_BOTTOM
	_menu.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_status = Kit.label("", 26)
	_status.visible = false
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_stylebox_override("normal", Kit.box(Kit.PANEL))
	_top.add_child(_status)
	_hud = Hud.new()
	_hud.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_top.add_child(_hud)
	_hud.setup(_stage)
	show_hud(true)
	_table = Table.new()
	_table.set_anchors_preset(Control.PRESET_FULL_RECT)
	_table.visible = false
	_table.closed.connect(func() -> void: _table.visible = false)
	_layer.add_child(_table)


## While a test runs only its stop button is there.
func _build_bar() -> void:
	_bar = HBoxContainer.new()
	_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(_bar)
	_menu_button = _bar_button("選單", true, open_menu)
	_hud_button = _bar_button("數據", true, show_hud)
	var gap := Control.new()
	gap.custom_minimum_size.x = BAR_GAP
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.add_child(gap)
	_bar_button("重新開始", false, func(_on: bool) -> void: _stage.restart())
	_bar_button("隱藏全部", false, func(_on: bool) -> void: set_ui_visible(false))
	_halt = Kit.button("停止測試")
	_halt.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_halt.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_halt.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_halt.custom_minimum_size.x = 260.0
	_halt.visible = false
	_halt.pressed.connect(func() -> void: _perf.stop())
	_screen.add_child(_halt)


func _bar_button(text: String, lit: bool, act: Callable) -> Button:
	var out := Kit.button(text, lit)
	out.add_theme_font_size_override("font_size", 28)
	if lit:
		out.toggled.connect(act)
	else:
		out.pressed.connect(act.bind(true))
	_bar.add_child(out)
	return out


func _new_input() -> void:
	if _input != null:
		_input.queue_free()
	_input = InputAdapter.new()
	add_child(_input)


## Another screen size, or the same one turned: the panels, the camera and the drag follow it.
func _fit_screen() -> void:
	var view := get_viewport()
	var size := view.get_visible_rect().size
	var top := UiKit.safe_top(view)
	var left := UiKit.safe_left(view)
	_stage.set_screen(size, top, UiKit.safe_bottom(view))
	for panel: Control in [_top, _menu, _bar]:
		panel.offset_left = left + SIDE
		panel.offset_right = -SIDE
	_top.offset_top = top + 12
	for low: Control in [_bar, _halt]:
		low.offset_bottom = -_bottom_margin()
		low.offset_top = low.offset_bottom
	_halt.offset_right = -SIDE
	_halt.offset_left = _halt.offset_right
	_menu.fit(size.y * MENU_SHARE)


## Pixels under the lowest button.
func _bottom_margin() -> float:
	return maxf(UiKit.safe_bottom(get_viewport()), GESTURE)


# --- tests and the old prototype -----------------------------------------------------------------


func _on_menu_asked(what: StringName) -> void:
	match what:
		&"cases":
			_start_test(Cases.Kind.CASES)
		&"compare":
			_start_test(Cases.Kind.COMPARE)
		&"soak":
			_start_test(Cases.Kind.SOAK)
		&"table":
			if not _perf.last_report.is_empty():
				show_report(_perf.last_report)
		&"old":
			_open_old()
		&"road":
			open_menu(false)


func _start_test(kind: Cases.Kind) -> void:
	open_menu(false)
	_bar.visible = false
	_hud.visible = false
	_halt.visible = true
	_status.visible = true
	_perf.start(kind, _stage)
	_show_status()


func _show_status() -> void:
	_status.text = Kit.plain(_perf.status())


func _on_perf_finished(report: Dictionary) -> void:
	_bar.visible = true
	_halt.visible = false
	_status.visible = false
	_hud.visible = _hud_button.button_pressed
	_hud.forget()
	_stage.plan.reset()
	if not report.is_empty():
		show_report(report)


## The R1/R2 prototype on top of a stage that sleeps meanwhile, with a way back.
func _open_old() -> void:
	open_menu(false)
	_layer.visible = false
	_stage.set_shown(false)
	# As it was judged and measured.
	_msaa_before_old = get_viewport().msaa_3d
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED
	_old = (load(OLD_SCENE) as PackedScene).instantiate()
	add_child(_old)
	(_old.find_child("Camera3D", true, false) as Camera3D).make_current()
	_old_layer = CanvasLayer.new()
	_old_layer.layer = 5
	add_child(_old_layer)
	var back := Kit.button("返回 R5")
	back.theme = Kit.theme()
	var corner := Control.PRESET_BOTTOM_LEFT
	back.set_anchors_and_offsets_preset(corner, Control.PRESET_MODE_MINSIZE, int(_bottom_margin()))
	back.custom_minimum_size.x = 200.0
	back.grow_vertical = Control.GROW_DIRECTION_BEGIN
	back.pressed.connect(_close_old)
	_old_layer.add_child(back)


func _close_old() -> void:
	_old.queue_free()
	_old_layer.queue_free()
	_old = null
	# It went on collecting the drags meant for the old prototype.
	_new_input()
	get_viewport().msaa_3d = _msaa_before_old
	_stage.set_shown(true)
	_layer.visible = true
	_hud.forget()

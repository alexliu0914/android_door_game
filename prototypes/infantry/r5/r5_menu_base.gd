extends PanelContainer
## What the R5 preview's menu is made of: tabs, and rows of buttons that know what is chosen.
## Buttons only call the stage's setters and then ask the stage what is chosen, so what is lit
## always is what is shown, also after a scenario or a test changed it. r5_menu.gd fills the tabs.

const Kit := preload("res://prototypes/infantry/r5/r5_menu_kit.gd")
const LABEL_WIDTH := 100.0
## Pixels a finger may roll up or down on a button before that counts as scrolling. With none, a
## tap on the phone that moves by a single pixel presses nothing.
const TAP_SLOP := 24

var _tabs: Array[Button] = []
var _pages: Array[VBoxContainer] = []
var _scroll: ScrollContainer
## Pixels the page may be high.
var _most: float = 600.0
## Every row of choices: the buttons, and what tells which one is chosen (-1 for none).
var _rows: Array[Array] = []
## Buttons that say on or off: the button, its name, and what tells its state.
var _switches: Array[Array] = []


func open_tab(index: int) -> void:
	for i in _pages.size():
		_pages[i].visible = i == index
	refresh()
	fit(_most)


func current_tab() -> int:
	for i in _pages.size():
		if _pages[i].visible:
			return i
	return -1


## The page may grow to `most` pixels; beyond that it scrolls.
func fit(most: float) -> void:
	_most = most
	var wanted := 0.0
	for page in _pages:
		if page.visible:
			wanted = page.get_combined_minimum_size().y
	_scroll.custom_minimum_size.y = minf(wanted, most)


## Lights the buttons for what is shown now.
func refresh() -> void:
	for i in _tabs.size():
		_tabs[i].set_pressed_no_signal(_pages[i].visible)
	for row in _rows:
		var chosen: int = (row[1] as Callable).call()
		var buttons: Array = row[0]
		for i in buttons.size():
			(buttons[i] as Button).set_pressed_no_signal(i == chosen)
	for entry in _switches:
		var on: bool = (entry[2] as Callable).call()
		var button := entry[0] as Button
		button.set_pressed_no_signal(on)
		button.text = "%s：%s" % [entry[1], "開" if on else "關"]


func _make_tabs(titles: Array[String]) -> void:
	var column := VBoxContainer.new()
	add_child(column)
	var bar := HBoxContainer.new()
	for i in titles.size():
		var tab := Kit.button(titles[i], true)
		tab.pressed.connect(open_tab.bind(i))
		bar.add_child(tab)
		_tabs.append(tab)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# A bar that comes and goes takes width from the wrapped notes: they grow by a line, which hides
	# it again, and so on without end within one frame.
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	_scroll.scroll_deadzone = TAP_SLOP
	column.add_child(_scroll)
	# Under the page: nearest the thumb, and on the same place however high the page is.
	column.add_child(bar)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(stack)
	for i in titles.size():
		var page := VBoxContainer.new()
		# Wrapped text knows its height only once it has its width.
		page.minimum_size_changed.connect(func() -> void: fit(_most))
		stack.add_child(page)
		_pages.append(page)


## A drag that starts on a button of a page still scrolls it. The other buttons keep their touches,
## or the thumb would steer the squad through them.
func _let_drags_through() -> void:
	for found in _scroll.find_children("*", "Button", true, false):
		(found as Button).mouse_filter = Control.MOUSE_FILTER_PASS


func _names(values: Array, pattern: String) -> Array[String]:
	var out: Array[String] = []
	for value: Variant in values:
		out.append(pattern % value)
	return out


func _row(page: VBoxContainer, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	page.add_child(row)
	var name_label := Kit.label(title)
	name_label.custom_minimum_size.x = LABEL_WIDTH if not title.is_empty() else 0.0
	name_label.visible = not title.is_empty()
	row.add_child(name_label)
	return row


func _choices(
	page: VBoxContainer, title: String, labels: Array[String], chosen: Callable, pick: Callable
) -> Array[Button]:
	var row := _row(page, title)
	var buttons: Array[Button] = []
	var small := labels.size() > 5
	for text in labels:
		small = small or text.length() > 8
	for i in labels.size():
		var button := Kit.button(labels[i], true)
		if small:
			button.add_theme_font_size_override("font_size", Kit.SMALL_FONT_SIZE)
		button.pressed.connect(_do.bind(pick.bind(i)))
		row.add_child(button)
		buttons.append(button)
	_rows.append([buttons, chosen])
	return buttons


func _switch(row: HBoxContainer, title: String, is_on: Callable, turn: Callable) -> void:
	var button := Kit.button(title, true)
	button.pressed.connect(func() -> void: _do(turn.bind(not is_on.call())))
	row.add_child(button)
	_switches.append([button, title, is_on])


func _press(row: HBoxContainer, title: String, act: Callable) -> Button:
	var button := Kit.button(title)
	button.pressed.connect(_do.bind(act))
	row.add_child(button)
	return button


func _do(act: Callable) -> void:
	act.call()
	refresh()

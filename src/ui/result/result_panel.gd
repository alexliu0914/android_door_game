class_name ResultPanel
extends CanvasLayer
## End-of-run screen for both outcomes (P3-4, GAME_DESIGN.md 11): win or defeat, kills, most
## soldiers, best combo, time and the run's seed (TEST_PLAN.md 7 reproduces runs from it), with
## the reason when the front fell with soldiers still in the reserve (P4-A5), and a button to
## play the same level again with a new seed and one back to the main menu.

signal restart_requested
signal menu_requested

var _title: Label
var _stats: Label
var _menu: Button


func _ready() -> void:
	layer = 10
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.65)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 32)
	center.add_child(box)
	_title = UiKit.label("", 88)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)
	_stats = UiKit.label("", 40)
	_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_stats)
	var again := UiKit.button("重新開始", 48)
	again.custom_minimum_size = Vector2(520, 128)
	again.pressed.connect(func() -> void: restart_requested.emit())
	box.add_child(again)
	_menu = UiKit.button("主選單", 48)
	_menu.custom_minimum_size = Vector2(520, 128)
	_menu.pressed.connect(func() -> void: menu_requested.emit())
	box.add_child(_menu)
	visible = false


## has_menu: whether there is a main menu to go back to (battle.tscn also runs on its own).
func show_result(world: SimWorld, has_menu: bool = true) -> void:
	var won := world.phase == SimWorld.Phase.WON
	var wiped := world.boss.front_wiped
	_title.text = title_text(won, wiped)
	_title.add_theme_color_override(
		"font_color", Color(1.0, 0.85, 0.3) if won else Color(1.0, 1.0, 1.0)
	)
	_stats.text = result_text(
		won,
		world.kills,
		world.peak_soldiers,
		world.best_combo,
		world.step_index * SimWorld.DT,
		world.run_seed
	)
	if wiped:
		_stats.text = front_wiped_text(world.reserve_count) + "\n" + _stats.text
	_menu.visible = has_menu
	visible = true


func title() -> String:
	return _title.text


func stats() -> String:
	return _stats.text


## `front_wiped`: lost with soldiers still waiting, so not the whole army fell.
static func title_text(won: bool, front_wiped: bool = false) -> String:
	if won:
		return "勝利"
	return "戰敗" if front_wiped else "全軍覆沒"


## Why a run with `reserve` soldiers still waiting was lost (BossRefill, P4-A5).
static func front_wiped_text(reserve: int) -> String:
	return "前線軍團全滅，緊急增援已用盡\n預備隊剩餘 %d 人未能上場" % reserve


static func result_text(
	won: bool, kills: int, peak: int, best_combo: int, seconds: float, run_seed: int
) -> String:
	var lines: PackedStringArray = [
		"擊殺 %d" % kills,
		"最高人數 %d" % peak,
		"最高 Combo %d" % best_combo,
		("通關 %d 秒" if won else "存活 %d 秒") % floori(seconds),
		"seed %d" % run_seed,
	]
	return "\n".join(lines)

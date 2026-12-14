class_name FailPanel
extends CanvasLayer
## Defeat screen (P1-5): what happened and a button to start again with a new seed.

signal restart_requested

var _stats: Label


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
	var title := UiKit.label("全軍覆沒", 88)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_stats = UiKit.label("", 40)
	_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_stats)
	var again := UiKit.button("重新開始", 48)
	again.custom_minimum_size = Vector2(520, 128)
	again.pressed.connect(func() -> void: restart_requested.emit())
	box.add_child(again)
	visible = false


func show_result(world: SimWorld) -> void:
	_stats.text = result_text(world.kills, world.step_index * SimWorld.DT, world.run_seed)
	visible = true


static func result_text(kills: int, seconds: float, run_seed: int) -> String:
	return "擊殺 %d\n存活 %d 秒\nseed %d" % [kills, floori(seconds), run_seed]

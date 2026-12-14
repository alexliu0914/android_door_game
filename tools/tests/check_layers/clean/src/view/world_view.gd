extends Node3D

var world := SimWorldFixture.new()


func _process(delta: float) -> void:
	world.step(delta)
	if Input.is_action_pressed("ui_left"):
		queue_free()

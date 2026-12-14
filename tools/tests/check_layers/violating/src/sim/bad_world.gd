extends Node3D

const VIEW := preload("res://src/view/fixture_view.gd")


func step() -> void:
	var x := randf()
	randomize()
	var rng := RandomNumberGenerator.new()
	if Input.is_action_pressed("ui_left"):
		x += 1.0
	var now := Time.get_ticks_msec()
	get_tree().quit()
	var renderer := FixtureView.new()
	var player := AudioStreamPlayer.new()
	var hud := $Hud

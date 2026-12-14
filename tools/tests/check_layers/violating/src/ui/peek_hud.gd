extends Control

var world: Object


func _ready() -> void:
	world._state.phase = 1
	get_world()._state = null
	self._local = 2
	super._ready()

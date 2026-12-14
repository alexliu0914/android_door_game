extends Node3D

var sim: Object


func _process(_delta: float) -> void:
	var stores: Array = [sim._soldiers]
	print(stores[0]._hp)

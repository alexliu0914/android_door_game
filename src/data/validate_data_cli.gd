extends SceneTree
## Headless entry point for tools/validate_data.sh. Runs the same DataRegistry validation the
## game runs at startup, so CI and the game can never disagree about what valid data is.
##
## Usage: godot --headless --script res://src/data/validate_data_cli.gd [-- --data-dir=<res path>]


func _initialize() -> void:
	var data_dir := DataRegistry.DATA_DIR
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--data-dir="):
			data_dir = arg.trim_prefix("--data-dir=")
	var registry := DataRegistry.load_dir(data_dir)
	for error in registry.errors:
		printerr("validate_data: ", error)
	if registry.is_valid():
		print(
			(
				"validate_data: %s ok (%d unit(s), %d enemy type(s))"
				% [data_dir, registry.units.size(), registry.enemies.size()]
			)
		)
	else:
		print("validate_data: %s has %d error(s)" % [data_dir, registry.errors.size()])
	quit(0 if registry.is_valid() else 1)

extends SceneTree
## Headless entry point for tools/validate_data.sh. In P0 every data/*.json must parse as JSON.
## P1 replaces the check with DataRegistry's schema and cross-reference validation, so the
## game and CI share one validator.

const DATA_DIR := "res://data"


func _initialize() -> void:
	var errors := PackedStringArray()
	var files := DirAccess.get_files_at(DATA_DIR)
	var checked := 0
	for file_name in files:
		if file_name.get_extension() != "json":
			continue
		checked += 1
		var error := _parse_error(DATA_DIR.path_join(file_name))
		if not error.is_empty():
			errors.append(error)
	for error in errors:
		printerr(error)
	print("validate_data: %d file(s) checked, %d error(s)" % [checked, errors.size()])
	quit(1 if errors.size() > 0 else 0)


func _parse_error(path: String) -> String:
	var json := JSON.new()
	var status := json.parse(FileAccess.get_file_as_string(path))
	if status != OK:
		return "%s:%d: %s" % [path, json.get_error_line(), json.get_error_message()]
	return ""

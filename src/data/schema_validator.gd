class_name SchemaValidator
extends RefCounted
## Checks a parsed JSON value against the small schema format in data/schema/*.schema.json
## (described in ARCHITECTURE.md section 5). Collects every problem instead of stopping at the
## first, so one validate run shows the whole list.

const ID_PATTERN := "^[a-z][a-z0-9_]*$"


static func validate(value: Variant, schema: Dictionary, path: String) -> PackedStringArray:
	var errors := PackedStringArray()
	_check(value, schema, path, errors)
	return errors


static func _check(
	value: Variant, schema: Dictionary, path: String, errors: PackedStringArray
) -> void:
	var kind := str(schema.get("type", ""))
	match kind:
		"object":
			_check_object(value, schema, path, errors)
		"array":
			_check_array(value, schema, path, errors)
		"number", "int":
			_check_number(value, schema, path, errors, kind == "int")
		"string":
			if not value is String or (value as String).is_empty():
				errors.append("%s: expected a non-empty string, got %s" % [path, _describe(value)])
		"id":
			_check_id(value, path, errors)
		"bool":
			if not value is bool:
				errors.append("%s: expected true or false, got %s" % [path, _describe(value)])
		_:
			errors.append("%s: schema has unknown type '%s'" % [path, kind])


static func _check_object(
	value: Variant, schema: Dictionary, path: String, errors: PackedStringArray
) -> void:
	if not value is Dictionary:
		errors.append("%s: expected an object, got %s" % [path, _describe(value)])
		return
	var object := value as Dictionary
	var fields := schema.get("fields", {}) as Dictionary
	for key: String in fields:
		if not object.has(key):
			if not (fields[key] as Dictionary).get("optional", false):
				errors.append("%s: missing field '%s'" % [path, key])
		else:
			_check(object[key], fields[key] as Dictionary, _join(path, key), errors)
	for key: Variant in object:
		if not fields.has(key):
			errors.append("%s: unknown field '%s'" % [path, key])


static func _check_array(
	value: Variant, schema: Dictionary, path: String, errors: PackedStringArray
) -> void:
	if not value is Array:
		errors.append("%s: expected an array, got %s" % [path, _describe(value)])
		return
	var array := value as Array
	var min_items := int(schema.get("min_items", 0))
	var max_items := int(schema.get("max_items", 1 << 30))
	if array.size() < min_items or array.size() > max_items:
		errors.append(
			"%s: expected %d to %d items, got %d" % [path, min_items, max_items, array.size()]
		)
	var items := schema.get("items", {}) as Dictionary
	for i in array.size():
		_check(array[i], items, "%s[%d]" % [path, i], errors)


static func _check_number(
	value: Variant, schema: Dictionary, path: String, errors: PackedStringArray, integral: bool
) -> void:
	# JSON.parse returns every number as a float, so "int" means "a float with no fraction".
	if not (value is float or value is int):
		errors.append("%s: expected a number, got %s" % [path, _describe(value)])
		return
	var number := float(value)
	if integral and number != floorf(number):
		errors.append("%s: expected a whole number, got %s" % [path, number])
	if schema.has("min") and number < float(schema["min"]):
		errors.append("%s: must be >= %s, got %s" % [path, schema["min"], number])
	if schema.has("max") and number > float(schema["max"]):
		errors.append("%s: must be <= %s, got %s" % [path, schema["max"], number])


static func _check_id(value: Variant, path: String, errors: PackedStringArray) -> void:
	var regex := RegEx.create_from_string(ID_PATTERN)
	if not value is String or regex.search(value as String) == null:
		errors.append(
			"%s: expected an id matching %s, got %s" % [path, ID_PATTERN, _describe(value)]
		)


static func _join(path: String, key: String) -> String:
	return key if path.is_empty() else "%s.%s" % [path, key]


static func _describe(value: Variant) -> String:
	return "%s (%s)" % [JSON.stringify(value), type_string(typeof(value))]

extends GutTest
## The data schema format (ARCHITECTURE.md 5): fields marked "optional" may be left out, every
## other field is required, and an optional field that is present is still checked.

const SCHEMA := {
	"type": "object",
	"fields":
	{
		"start": {"type": "number"},
		"top": {"type": "number", "optional": true},
	},
}


func test_an_optional_field_may_be_left_out() -> void:
	assert_eq(SchemaValidator.validate({"start": 1.0}, SCHEMA, ""), PackedStringArray())


func test_a_required_field_may_not() -> void:
	assert_eq(
		SchemaValidator.validate({"top": 1.0}, SCHEMA, ""),
		PackedStringArray([": missing field 'start'"])
	)


func test_an_optional_field_that_is_present_is_checked() -> void:
	var errors := SchemaValidator.validate({"start": 1.0, "top": "high"}, SCHEMA, "")
	assert_eq(errors.size(), 1)
	assert_string_contains(errors[0], "top: expected a number")

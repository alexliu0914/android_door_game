extends GutTest
## The diagnostic app for the broken soldiers (prototypes/diag/): each variant is the game's own
## shader with exactly the change its name says, so the phone's verdict on it means something.

const Shaders := preload("res://prototypes/diag/diag_shaders.gd")
const Static := preload("res://prototypes/diag/diag_static.gd")
const Soldiers := preload("res://prototypes/diag/diag_soldiers.gd")
const Bank := preload("res://prototypes/infantry/r5/r5_bank.gd")
const Sheet := preload("res://prototypes/diag/diag_sheet.gd")


func test_every_variant_finds_its_place_in_the_game_shader() -> void:
	var made := Shaders.new()
	for shader: Shader in [
		made.static_pose(),
		made.exact(),
		made.no_flat(),
		made.no_arrays(),
		made.neither(),
		made.two_sided(),
		made.late_depth(),
	]:
		assert_ne(shader.code, Shaders.FORMAL.code)
		assert_false(shader.get_shader_uniform_list().is_empty(), "it compiles")
	assert_eq(made.problems, PackedStringArray())


func test_the_static_mode_reads_no_bone_texture() -> void:
	var code := Shaders.new().static_pose().code
	var vertex := code.substr(code.find("void vertex()"))
	vertex = vertex.left(vertex.find("void fragment()"))
	assert_false(vertex.contains("bone_pose") or vertex.contains("texelFetch"))


func test_the_likely_fix_only_changes_how_the_coat_travels() -> void:
	var before := Shaders.FORMAL.code.split("\n")
	var after := Shaders.new().neither().code.split("\n")
	var gone := Array(before).filter(func(line: String) -> bool: return not after.has(line))
	assert_eq(gone.size(), 4)
	for line: String in gone:
		assert_true(line.contains("coat"), line)


func test_the_static_mesh_is_a_standing_soldier() -> void:
	var model := load(SoldierModel.LITE) as SoldierModel
	var bank := Bank.new()
	bank.setup(Soldiers.OLD_MODEL % "lite")
	assert_eq(bank.image.get_data(), model.bones.get_image().get_data(), "the same bone texture")
	var mesh := Static.pose(model, bank.image, SoldierModel.Clip.IDLE)
	assert_eq(mesh.surface_get_array_len(0), model.vertices)
	var box := mesh.get_aabb()
	assert_between(box.size.y, 0.75, 1.0, "as tall as a soldier")
	assert_almost_eq(box.position.y, 0.0, 0.03, "feet on the ground")


func test_every_mode_has_a_letter_and_a_name() -> void:
	assert_eq(Soldiers.TITLES.size(), Soldiers.Mode.size())
	assert_eq(Soldiers.LETTERS.length(), Soldiers.Mode.size())


func test_holes_are_the_sky_and_not_the_road() -> void:
	var picture := Image.create_empty(20, 10, false, Image.FORMAT_RGBA8)
	picture.fill(Color(0.33, 0.37, 0.43))
	picture.fill_rect(Rect2i(8, 4, 8, 4), Sheet.SKY)
	assert_eq(Sheet.sky_pixels(picture), 32)

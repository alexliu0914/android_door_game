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
		made.in_fragment(),
		made.without_texture(),
	]:
		assert_ne(shader.code, Shaders.FORMAL.code)
		assert_false(shader.get_shader_uniform_list().is_empty(), "it compiles")
	assert_eq(made.problems, PackedStringArray())


func test_the_static_mode_reads_no_bone_texture() -> void:
	var code := Shaders.new().static_pose().code
	var vertex := code.substr(code.find("void vertex()"))
	vertex = vertex.left(vertex.find("void fragment()"))
	assert_false(vertex.contains("bone_pose") or vertex.contains("texelFetch"))


func test_with_the_coat_in_fragment_the_vertex_stage_is_the_prototypes() -> void:
	var ours := _vertex_stage(Shaders.new().in_fragment().code)
	assert_eq(ours, _vertex_stage(Shaders.PROTOTYPE.code))
	assert_true(ours.contains("bone_pose"))


func test_the_fixed_pose_covers_a_whole_row_of_the_bone_texture() -> void:
	for path: String in [SoldierModel.STANDARD, SoldierModel.LITE]:
		assert_eq((load(path) as SoldierModel).bones.get_width(), Shaders.FIXED_ROWS)
	assert_false(Shaders.new().without_texture().code.contains("texelFetch"))


func test_without_flat_and_arrays_only_the_coat_lines_change() -> void:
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


func test_a_crop_unlike_the_first_says_by_how_much() -> void:
	var first := Image.create_empty(10, 10, false, Image.FORMAT_RGBA8)
	first.fill(Color.BLACK)
	var other := first.duplicate() as Image
	other.fill_rect(Rect2i(0, 0, 5, 5), Color.WHITE)
	assert_eq(Sheet.share_unlike(first, first), 0.0)
	assert_almost_eq(Sheet.share_unlike(other, first), 0.25, 0.001)


static func _vertex_stage(code: String) -> String:
	var from := code.find("mat4 bone_row(")
	return code.substr(from, code.find("void fragment()") - from).strip_edges()

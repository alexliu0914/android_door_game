extends GutTest
## The diagnostic app for the broken soldiers (prototypes/diag/): each variant is the game's own
## shader with exactly the change its name says, so the phone's verdict on it means something.

const Shaders := preload("res://prototypes/diag/diag_shaders.gd")
const Skinning := preload("res://prototypes/diag/diag_skinning.gd")
const Soldiers := preload("res://prototypes/diag/diag_soldiers.gd")
const Sheet := preload("res://prototypes/diag/diag_sheet.gd")


func test_every_mode_makes_its_own_shader() -> void:
	var army := ArmyView.new()
	add_child_autofree(army)
	army.setup(DataRegistry.load_dir(), null)
	var soldiers := Soldiers.new()
	add_child_autofree(soldiers)
	soldiers.setup(army)
	var codes := {}
	for mode: Soldiers.Mode in Soldiers.Mode.values():
		soldiers.choose(mode)
		var shader := soldiers.material().shader
		assert_false(shader.get_shader_uniform_list().is_empty(), soldiers.title())
		assert_false(codes.has(shader.code), soldiers.title())
		codes[shader.code] = true
	assert_eq(soldiers.shaders.problems, PackedStringArray())


func test_the_rewritten_vertex_stage_has_no_branch() -> void:
	for poses: String in [Skinning.FIVE_POSES, Skinning.TWO_POSES]:
		for add: String in [Skinning.ADD_SMOOTH, Skinning.ADD_FILTERED, Skinning.ADD_WHOLE]:
			var code := Skinning.with(Shaders.FORMAL.code, [add, poses])
			var from := code.find("void add_pose(")
			var stage := code.substr(from, code.find(Skinning.TO) - from)
			assert_false(stage.contains("if ("))
			assert_eq(code.count("void vertex()"), 1)
			assert_false(code.contains("bone_row"))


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

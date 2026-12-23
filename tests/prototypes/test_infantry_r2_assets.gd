extends GutTest
## The R2 infantry models of P4-A6.0-R2 as Godot imports them: budget, size, single surface,
## colours and the vertex data the R2 shader animates and shades with.

const Models := preload("res://prototypes/infantry/infantry_models.gd")
const PART_COUNT := 6
const ARMS := 3
const HEAD := 4
const LEG_PARTS: Array[int] = [1, 2]
## The second review's budgets.
const BUDGETS := {"lite": [400, 550], "standard": [800, 1100], "standard_narrow": [800, 1100]}

var _stats: Dictionary


func before_all() -> void:
	_stats = Models.read_stats()["r2"]


func _mesh(variant: String) -> Mesh:
	return Models.load_mesh("infantry_r2_" + variant)


func test_each_model_is_one_surface_within_its_triangle_budget() -> void:
	for variant in Models.R2_VARIANTS:
		var mesh := _mesh(variant)
		var built: Dictionary = _stats["models"][variant]
		assert_eq(mesh.get_surface_count(), 1, "%s: one surface, one material" % variant)
		var arrays := mesh.surface_get_arrays(0)
		var triangles: int = (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		assert_eq(triangles, int(built["triangles"]), "%s triangles" % variant)
		assert_between(triangles, BUDGETS[variant][0], BUDGETS[variant][1], "%s budget" % variant)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		assert_between(
			verts.size(),
			int(built["vertices"]),
			int(built["vertices"] * 1.03),
			"%s vertices" % variant
		)


func test_models_stand_on_the_origin_and_face_forward() -> void:
	var spacing := DataRegistry.load_dir().battle.formation_spacing
	for variant in Models.R2_VARIANTS:
		var box := _mesh(variant).get_aabb()
		assert_almost_eq(box.position.y, 0.0, 0.001, "%s feet on the ground" % variant)
		assert_almost_eq(box.end.y, float(_stats["height"]), 0.01, "%s height" % variant)
		assert_almost_eq(box.get_center().x, 0.0, 0.03, "%s centred" % variant)
		# Thicker arms than R1: a slot holds the model from scale 0.95 down.
		assert_lte(box.size.x * 0.95, spacing, "%s fits its slot at scale 0.95" % variant)
		assert_lt(box.position.z, -box.end.z, "%s faces -z" % variant)


func test_rest_pose_aims_the_rifle_straight_ahead() -> void:
	var muzzle: Array = _stats["muzzle"]
	for variant in Models.R2_VARIANTS:
		var verts: PackedVector3Array = _mesh(variant).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var front := verts[0]
		for v in verts:
			if v.z < front.z:
				front = v
		# With the animation off the mesh is drawn as built, so the foremost point is the
		# muzzle, in line with the grip: nothing in the pose suggests another firing direction.
		assert_almost_eq(front.x, float(muzzle[0]), 0.04, "%s muzzle x" % variant)
		assert_almost_eq(front.y, float(muzzle[1]), 0.04, "%s muzzle y" % variant)


func test_animation_masks_survive_the_import() -> void:
	var hip: float = _stats["hip_y"]
	var knee: float = _stats["knee_y"]
	for variant in Models.R2_VARIANTS:
		var arrays := _mesh(variant).surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var seen := {}
		var bad := 0
		for i in verts.size():
			var part := roundi(uv[i].x)
			seen[part] = true
			if absf(uv[i].x - part) > 0.01 or uv[i].y < -0.001 or uv[i].y > 1.001:
				bad += 1
			if not part in LEG_PARTS:
				continue
			var expected := clampf((hip - verts[i].y) / hip, 0.0, 1.0)
			if absf(uv[i].y - expected) > 0.01 or (part == 1) != (verts[i].x < 0.0):
				bad += 1
			# The shin weight: nothing above the knee bends, everything below it does.
			if verts[i].y > knee + 0.03 and uv2[i].y > 0.01:
				bad += 1
			if verts[i].y < knee - 0.03 and uv2[i].y < 0.99:
				bad += 1
		assert_eq(seen.size(), PART_COUNT, "%s uses every part" % variant)
		assert_eq(bad, 0, "%s mask values" % variant)


func test_arms_run_from_fixed_shoulders_to_hands_that_carry_the_rifle() -> void:
	var shoulder: float = _stats["shoulder_y"]
	for variant in Models.R2_VARIANTS:
		var arrays := _mesh(variant).surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var fixed := 0
		var carried := 0
		var loose_rifle := 0
		for i in verts.size():
			if roundi(uv[i].x) != ARMS:
				continue
			if uv[i].y < 0.01 and verts[i].y > shoulder - 0.07:
				fixed += 1
			if uv[i].y > 0.99:
				carried += 1
			# Everything ahead of the hands is rifle and must move as one piece.
			if verts[i].z < -0.25 and uv[i].y < 0.99:
				loose_rifle += 1
		assert_gt(fixed, 8, "%s shoulders stay on the torso" % variant)
		assert_gt(carried, 40, "%s hands and rifle" % variant)
		assert_eq(loose_rifle, 0, "%s rifle is rigid" % variant)


func test_occlusion_and_gloss_are_packed_in_uv2() -> void:
	for variant in Models.R2_VARIANTS:
		var arrays := _mesh(variant).surface_get_arrays(0)
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var bad := 0
		var glossy := 0
		var shaded := 0
		var open := 0
		for i in uv2.size():
			var gloss := 1.0 if uv2[i].x > 1.5 else 0.0
			var ao := uv2[i].x - 2.0 * gloss
			if ao < 0.29 or ao > 1.001:
				bad += 1
			if ao < 0.6:
				shaded += 1
			if ao > 0.95:
				open += 1
			if gloss > 0.0:
				glossy += 1
				if roundi(uv[i].x) != HEAD:
					bad += 1
		assert_eq(bad, 0, "%s occlusion range, gloss only on the helmet" % variant)
		assert_gt(glossy, 30, "%s has a glossy helmet" % variant)
		# A bake that came out flat, all dark or all open, would shade nothing.
		assert_gt(shaded, 20, "%s has occluded creases" % variant)
		assert_gt(open, 20, "%s has open surfaces" % variant)


func test_vertex_colours_carry_the_palette() -> void:
	var palette: Dictionary = Models.read_stats()["palette_srgb"]
	var wanted: Array[String] = ["helmet", "stripe", "uniform", "skin", "pack", "boot", "gun"]
	for variant in Models.R2_VARIANTS:
		var colors: PackedColorArray = _mesh(variant).surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		for name in wanted:
			var target := Color(palette[name]).srgb_to_linear()
			var found := false
			for c in colors:
				if absf(c.r - target.r) + absf(c.g - target.g) + absf(c.b - target.b) < 0.03:
					found = true
					break
			assert_true(found, "%s has the %s colour" % [variant, name])


func test_narrow_stripe_is_fifteen_percent_narrower() -> void:
	var white := Color(Models.read_stats()["palette_srgb"]["stripe"]).srgb_to_linear()
	var widths := {}
	for variant: String in ["standard", "standard_narrow"]:
		var arrays := _mesh(variant).surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var half := 0.0
		for i in verts.size():
			if absf(colors[i].r - white.r) < 0.02 and absf(colors[i].b - white.b) < 0.02:
				half = maxf(half, absf(verts[i].x))
		widths[variant] = half
	assert_almost_eq(widths["standard"], float(_stats["stripe_half"]), 0.001)
	assert_almost_eq(widths["standard_narrow"] / widths["standard"], 0.85, 0.01)

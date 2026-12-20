extends GutTest
## The R1 infantry models of P4-A6.0 as Godot imports them: size, origin, single surface,
## colours and the animation masks the vertex shader relies on. tools/art/build_infantry.py
## checks the same geometry before export; this checks it survives the GLB and the importer.

const Models := preload("res://prototypes/infantry/infantry_models.gd")
const PART_COUNT := 5
const LEG_PARTS: Array[int] = [1, 2]

var _stats: Dictionary


func before_all() -> void:
	_stats = Models.read_stats()


func _arrays(quality: String) -> Array:
	return Models.load_mesh("infantry_" + quality).surface_get_arrays(0)


func test_each_model_is_one_surface_with_the_built_triangle_count() -> void:
	for quality in Models.R1_QUALITIES:
		var mesh := Models.load_mesh("infantry_" + quality)
		var built: Dictionary = _stats["models"][quality]
		assert_eq(mesh.get_surface_count(), 1, "%s: one surface, so one draw call" % quality)
		var indices: PackedInt32Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
		assert_eq(indices.size() / 3, int(built["triangles"]), "%s triangles" % quality)
		var verts: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		# The exporter splits a few more vertices than the build script counts (normals it cannot
		# share); a jump would mean the smooth shading or the colour seams were lost.
		assert_between(
			verts.size(),
			int(built["vertices"]),
			int(built["vertices"] * 1.03),
			"%s vertices" % quality
		)


func test_models_stand_on_the_origin_and_fit_their_formation_slot() -> void:
	var spacing := DataRegistry.load_dir().battle.formation_spacing
	for quality in Models.R1_QUALITIES:
		var box := Models.load_mesh("infantry_" + quality).get_aabb()
		assert_almost_eq(box.position.y, 0.0, 0.001, "%s feet on the ground" % quality)
		assert_almost_eq(box.end.y, 0.9, 0.01, "%s is 0.9 m tall" % quality)
		assert_almost_eq(box.get_center().x, 0.0, 0.03, "%s centred" % quality)
		assert_lte(box.size.x, spacing, "%s is no wider than the formation spacing" % quality)
		# Forward is -z: the rifle reaches further ahead than the backpack does behind.
		assert_lt(box.position.z, -box.end.z, "%s faces -z" % quality)


func test_animation_masks_survive_the_import() -> void:
	var hip: Array = _stats["pivots"]["leg_l"]
	for quality in Models.R1_QUALITIES:
		var arrays := _arrays(quality)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		assert_eq(uv.size(), verts.size(), "%s has part ids" % quality)
		assert_eq(uv2.size(), verts.size(), "%s has joints" % quality)
		var seen := {}
		var bad := 0
		for i in verts.size():
			var part := roundi(uv[i].x)
			seen[part] = true
			if absf(uv[i].x - part) > 0.01 or uv[i].y < -0.001 or uv[i].y > 1.001:
				bad += 1
			if part in LEG_PARTS:
				# A leg vertex is further along the leg the lower it is, and turns about the hip.
				var expected := clampf((hip[0] - verts[i].y) / hip[0], 0.0, 1.0)
				if (
					absf(uv[i].y - expected) > 0.01
					or not uv2[i].is_equal_approx(Vector2(hip[0], hip[1]))
				):
					bad += 1
				# Left leg on the left: the shader swings the two against each other.
				if (part == 1) != (verts[i].x < 0.0):
					bad += 1
		assert_eq(seen.size(), PART_COUNT, "%s uses every part" % quality)
		assert_eq(bad, 0, "%s mask values" % quality)


func test_vertex_colours_carry_the_palette() -> void:
	var palette: Dictionary = _stats["palette_srgb"]
	for quality in Models.R1_QUALITIES:
		var colors: PackedColorArray = _arrays(quality)[Mesh.ARRAY_COLOR]
		assert_gt(colors.size(), 0, "%s has vertex colours" % quality)
		for wanted: String in ["helmet", "stripe", "uniform", "skin", "pack", "boot", "gun"]:
			# The GLB stores linear colours.
			var target := Color(palette[wanted]).srgb_to_linear()
			var found := false
			for c in colors:
				if absf(c.r - target.r) + absf(c.g - target.g) + absf(c.b - target.b) < 0.03:
					found = true
					break
			assert_true(found, "%s has the %s colour" % [quality, wanted])

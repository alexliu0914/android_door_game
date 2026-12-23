extends RefCounted
## Turns the skinned mesh of an imported R5 GLB into one a MultiMesh can draw (P4-A6.0-R5-3).
## A MultiMesh does not run the engine's skinning, so the two bones of each vertex and their
## weight travel in CUSTOM0 and the vertex shader reads the matrices from r5_bank.gd's texture.
##
## CUSTOM0, four 8 bit normalised channels:
##   r  first bone, as its column in the bank's texture / 255
##   g  second bone / 255
##   b  weight of the first bone; the second has the rest
##   a  0, or 1..4 / 255: which hideable bone (r5_bank.gd) this vertex vanishes with
## COLOR is white on every vertex: the shader reads vertex colour times instance colour, so white
## hands it the four extra instance values unchanged.

const MAX_WEIGHTS := 2
## Third and further weights above this are reported: the exporter promised two.
const LOST_WEIGHT := 0.02
const CUSTOM_FORMAT := Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT


## `hide_of` maps a bone column to 1..4 for the bones a clip can hide. Problems are appended to
## `problems`; a mesh that cannot be used at all gives null.
static func build(source: Mesh, hide_of: Dictionary, problems: PackedStringArray) -> ArrayMesh:
	if source == null or source.get_surface_count() == 0:
		problems.append("the model has no mesh surface")
		return null
	if source.get_surface_count() != 1:
		problems.append("%d surfaces, one expected" % source.get_surface_count())
	var arrays := source.surface_get_arrays(0)
	for wanted: Array in [
		[Mesh.ARRAY_BONES, "bone indices"],
		[Mesh.ARRAY_WEIGHTS, "bone weights"],
		[Mesh.ARRAY_NORMAL, "normals"],
		[Mesh.ARRAY_TEX_UV, "a UV set"],
		[Mesh.ARRAY_INDEX, "indices"],
	]:
		if arrays[wanted[0]] == null:
			problems.append("the mesh has no %s" % wanted[1])
			return null
	if arrays[Mesh.ARRAY_TANGENT] == null:
		arrays = _with_tangents(arrays)
	var count: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var white := PackedColorArray()
	white.resize(count)
	white.fill(Color.WHITE)
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	for slot: int in [
		Mesh.ARRAY_VERTEX,
		Mesh.ARRAY_NORMAL,
		Mesh.ARRAY_TANGENT,
		Mesh.ARRAY_TEX_UV,
		Mesh.ARRAY_INDEX,
	]:
		out[slot] = arrays[slot]
	out[Mesh.ARRAY_COLOR] = white
	out[Mesh.ARRAY_CUSTOM0] = _pack_bones(arrays, count, hide_of, problems)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out, [], {}, CUSTOM_FORMAT)
	return mesh


static func _pack_bones(
	arrays: Array, count: int, hide_of: Dictionary, problems: PackedStringArray
) -> PackedByteArray:
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var per: int = bones.size() / count
	var packed := PackedByteArray()
	packed.resize(count * 4)
	var lossy := 0
	var loose := 0
	for v in count:
		var best := Vector2i(0, 0)
		var most := Vector2(0.0, 0.0)
		var total := 0.0
		for k in per:
			var w := weights[v * per + k]
			var b := bones[v * per + k]
			total += w
			if w > most.x:
				most = Vector2(w, most.x)
				best = Vector2i(b, best.x)
			elif w > most.y:
				most.y = w
				best.y = b
		if total < 0.5:
			loose += 1
			most.x = 1.0
		if total - most.x - most.y > LOST_WEIGHT:
			lossy += 1
		if most.y <= 0.0:
			best.y = best.x
		var hide: int = hide_of.get(best.x, 0)
		# Any share of a hideable bone is enough, or a seam vertex would stretch a triangle.
		if hide == 0 and most.y > 0.0:
			hide = hide_of.get(best.y, 0)
		packed[v * 4] = best.x
		packed[v * 4 + 1] = best.y
		packed[v * 4 + 2] = roundi(most.x / (most.x + most.y) * 255.0)
		packed[v * 4 + 3] = hide
	if lossy > 0:
		problems.append("%d vertices have more than %d weights" % [lossy, MAX_WEIGHTS])
	if loose > 0:
		problems.append("%d vertices have no weight" % loose)
	return packed


static func _with_tangents(arrays: Array) -> Array:
	var tool := SurfaceTool.new()
	tool.create_from_arrays(arrays)
	tool.generate_tangents()
	return tool.commit_to_arrays()

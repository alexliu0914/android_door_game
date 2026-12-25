extends RefCounted
## A soldier's mesh frozen in the first frame of a clip, posed on the CPU: what is left of the
## game's drawing when no shader reads the bone texture (mode B).


## `image` is the bone texture as the prototype's bank made it: reading model.bones back from a
## phone's graphics chip could cost it its precision.
static func pose(model: SoldierModel, image: Image, clip: SoldierModel.Clip) -> ArrayMesh:
	var arrays := model.mesh.surface_get_arrays(0)
	var bones: PackedByteArray = arrays[Mesh.ARRAY_CUSTOM0]
	var row := model.clip_row[clip]
	var places: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	var flags := image.get_pixel(model.hide_column, row)
	for v in places.size():
		var share := bones[v * 4 + 2] / 255.0
		var a := _bone(image, bones[v * 4], row)
		var b := _bone(image, bones[v * 4 + 1], row)
		var group := bones[v * 4 + 3]
		var rest := places[v]
		if group > 0 and flags[group - 1] < 0.5:
			rest = model.hide_at[group - 1]
		places[v] = (a * rest).lerp(b * rest, 1.0 - share)
		normals[v] = (a.basis * normals[v]).lerp(b.basis * normals[v], 1.0 - share).normalized()
		var t := Vector3(tangents[v * 4], tangents[v * 4 + 1], tangents[v * 4 + 2])
		t = (a.basis * t).lerp(b.basis * t, 1.0 - share).normalized()
		for k in 3:
			tangents[v * 4 + k] = t[k]
	arrays[Mesh.ARRAY_VERTEX] = places
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	var out := ArrayMesh.new()
	var format := Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	return out


## The three texels are the rows of the 3x4 matrix.
static func _bone(image: Image, bone: int, row: int) -> Transform3D:
	var x := image.get_pixel(bone * 3, row)
	var y := image.get_pixel(bone * 3 + 1, row)
	var z := image.get_pixel(bone * 3 + 2, row)
	return Transform3D(
		Vector3(x.r, y.r, z.r),
		Vector3(x.g, y.g, z.g),
		Vector3(x.b, y.b, z.b),
		Vector3(x.a, y.a, z.a)
	)

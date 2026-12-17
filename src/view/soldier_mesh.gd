class_name SoldierMesh
extends RefCounted
## The soldier placeholder (P4-A3): the old 0.4 x 0.9 x 0.4 block, which looks the same from every
## side, plus a short dark gun barrel sticking out of its front at chest height, so the way a
## soldier faces (its aim in the boss fight) can be seen. One mesh, so the whole army is still one
## MultiMesh draw; the barrel is darkened by vertex colour (unit_flash.gdshader multiplies it in).

const BODY := Vector3(0.4, 0.9, 0.4)
const BARREL := Vector3(0.08, 0.08, 0.34)
## Barrel centre relative to the body's centre: forward (-z) of the front face, at chest height.
const BARREL_AT := Vector3(0.1, 0.12, -0.3)
const BARREL_SHADE := Color(0.22, 0.22, 0.25)


static func build() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box(st, BODY, Vector3.ZERO, Color.WHITE)
	_add_box(st, BARREL, BARREL_AT, BARREL_SHADE)
	return st.commit()


static func _add_box(st: SurfaceTool, size: Vector3, at: Vector3, shade: Color) -> void:
	var box := BoxMesh.new()
	box.size = size
	var arrays := box.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for idx in indices:
		st.set_color(shade)
		st.set_normal(normals[idx])
		st.add_vertex(verts[idx] + at)

class_name MuzzleFlash
extends RefCounted
## The mesh and material of a muzzle flash (P4-A6.1): two crossed quads with a soft flame, so it
## shows from above, behind and the side, small enough not to hide the soldier or a gate.

const SHADER := preload("res://assets/infantry/r5/shaders/muzzle_flash.gdshader")
## Metres of a fresh flash at size 1. UV.y runs from the gun's mouth (0) to the tip (1).
const LENGTH := 0.55
const HALF_WIDTH := 0.17
## The flame starts this far inside the barrel.
const INSIDE := 0.03


static func mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for across: Vector3 in [Vector3.RIGHT, Vector3.UP]:
		for corner: Vector2 in [
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)
		]:
			st.set_uv(corner)
			st.set_color(Color.WHITE)
			var side := across * (corner.x * 2.0 - 1.0) * HALF_WIDTH
			st.add_vertex(side + Vector3(0.0, 0.0, INSIDE - corner.y * LENGTH))
	return st.commit()


static func material() -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = SHADER
	return out

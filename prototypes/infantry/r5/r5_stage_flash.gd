extends RefCounted
## A soft muzzle flash for both lanes. The game's flash is a plain pale box, which reads as a
## sheet of paper beside the R5 gun; the clips' recoil is small, so the flash has to carry a shot.
## Swaps the mesh and the material of the bullets' own flash pool; number, life and place stay
## r5_bullets.gd's, and it stays one draw call.

const SHADER := preload("res://prototypes/infantry/r5/shaders/r5_muzzle.gdshader")
const Bullets := preload("res://prototypes/infantry/r5/r5_bullets.gd")
## Metres of a fresh flash.
const LENGTH := 0.55
const HALF_WIDTH := 0.17


## `unit`: how many metres the pool draws one unit of the mesh (r5_bullets.gd's flash sizes).
static func soften(bullets: Bullets, unit: float) -> void:
	var pool := bullets.get_node("Muzzles") as PopPool
	pool.multimesh.mesh = _flame(1.0 / unit)
	var material := ShaderMaterial.new()
	material.shader = SHADER
	pool.material_override = material


## Two quads along the barrel, so the flame shows from above, behind and the side.
static func _flame(size: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for across: Vector3 in [Vector3.RIGHT, Vector3.UP]:
		for corner: Vector2 in [
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)
		]:
			st.set_uv(corner)
			st.set_color(Color.WHITE)
			var place := across * (corner.x * 2.0 - 1.0) * HALF_WIDTH * size
			st.add_vertex(place + Vector3(0.0, 0.0, (0.03 - corner.y * LENGTH) * size))
	return st.commit()

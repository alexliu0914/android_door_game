class_name SoldierModel
extends Resource
## One level of detail of the R5 soldier as the game loads it (P4-A6.1, ARCHITECTURE.md 6.1):
## a mesh a MultiMesh can draw, its three textures, and every animation clip baked into one
## floating point texture that shaders/soldier.gdshader reads. Made by tools/art/bake_soldiers.gd
## from the art source; nothing is worked out at run time, so a battle starts without a pause.
##
## The bone texture has one row per frame at FPS. Each bone has TEXELS_PER_BONE texels, the rows of
## the 3x4 matrix that takes a rest pose vertex to game space (feet on y = 0, facing -z). The last
## texel of a row says which hideable bones show. A clip fills rows row .. row + frames; its last
## row equals its first when it loops, so the shader never has to wrap.

## The baked clips. The army plays AIM and RUN_AIM with their full recoil twins (…_KICK) blended in
## by each soldier's own shots; SHOOT and RUN_SHOOT are the same two layers as one authored loop.
enum Clip { IDLE, RUN, SHOOT, RUN_SHOOT, HIT, DEFEAT, AIM, AIM_KICK, RUN_AIM, RUN_AIM_KICK }

const FPS := 30.0
const TEXELS_PER_BONE := 3
const MAX_HIDEABLE := 4
const STANDARD := "res://assets/infantry/r5/models/soldier_standard.res"
const LITE := "res://assets/infantry/r5/models/soldier_lite.res"

@export var mesh: ArrayMesh
@export var bones: ImageTexture
@export var base_map: Texture2D
@export var normal_map: Texture2D
@export var orm_map: Texture2D
## By Clip: the first row and the frames of the clip.
@export var clip_row := PackedInt32Array()
@export var clip_frames := PackedInt32Array()
## By row: the gun's mouth for a soldier standing on the origin.
@export var muzzles := PackedVector3Array()
## Rest pose joints of the hideable bones, in the order of the flags in the last texel.
@export var hide_at := PackedVector3Array()
@export var hide_column: int = 0
## Bit n is set when bone n belongs to the legs.
@export var leg_mask: int = 0
@export var head_bone: int = -1
@export var triangles: int = 0
@export var vertices: int = 0
## SHA-256 of the art source this was baked from (tests/view/test_soldier_assets.gd compares it).
@export var source_sha: String = ""


## First row and frames of a clip, then of its full recoil twin, as the shader takes them.
func clip_pair(clip: Clip, kick: Clip) -> Vector4:
	return Vector4(clip_row[clip], clip_frames[clip], clip_row[kick], clip_frames[kick])


func seconds(clip: Clip) -> float:
	return clip_frames[clip] / FPS


## The gun's mouth at a phase (0..1) of a loop with its recoil twin blended in by `kick`.
func muzzle(clip: Clip, twin: Clip, phase: float, kick: float) -> Vector3:
	var calm := muzzles[clip_row[clip] + roundi(phase * clip_frames[clip])]
	if kick <= 0.0:
		return calm
	return calm.lerp(muzzles[clip_row[twin] + roundi(phase * clip_frames[twin])], kick)

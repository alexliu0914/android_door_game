extends GutTest
## The R5 army renderer (P4-A6.0-R5-3): the values it hands the shader for each soldier, the
## clip changes, and its switches. How it looks is judged from pictures, not here.

const Bank := preload("res://prototypes/infantry/r5/r5_bank.gd")
const Renderer := preload("res://prototypes/infantry/r5/r5_renderer.gd")
const Shadows := preload("res://prototypes/infantry/r5/r5_contact_shadows.gd")
const Fixture := preload("res://tests/prototypes/r5_fixture.gd")
const CAPACITY := 6

var _bank: Bank
var _renderer: Renderer
var _x := PackedFloat32Array([1.0, -2.0, 3.0])
var _z := PackedFloat32Array([-1.0, 0.5, 0.0])
var _flash := PackedFloat32Array([0.0, 0.7, 0.0])
var _phase := PackedFloat32Array([0.25, 1207.5, -0.25])
var _kick := PackedFloat32Array([0.0, 1.0, 0.5])
var _size := PackedFloat32Array([1.0, 0.5, 0.0])


func before_all() -> void:
	var scene := Fixture.scene()
	_bank = Bank.new()
	_bank.build(scene)
	scene.free()


func before_each() -> void:
	_renderer = Renderer.new()
	add_child_autofree(_renderer)
	_renderer.setup(_bank, CAPACITY)


func _value(soldier: int, slot: int) -> float:
	return _renderer.buffer()[soldier * Renderer.STRIDE + slot]


func _param(key: String) -> Variant:
	return (_renderer.material_override as ShaderMaterial).get_shader_parameter(key)


func _draw(n: int = 3) -> void:
	_renderer.draw(n, _x, _z, _flash, _phase, _kick, _size)


func test_instances_hold_place_size_and_state() -> void:
	_draw()
	assert_eq(_renderer.multimesh.visible_instance_count, 3)
	assert_eq(_renderer.buffer().size(), CAPACITY * Renderer.STRIDE)
	assert_eq(_value(1, 3), -2.0, "x")
	assert_eq(_value(1, 7), 0.0, "feet on the ground")
	assert_eq(_value(1, 11), 0.5, "z")
	for axis: int in [0, 5, 10]:
		assert_eq(_value(1, axis), 0.5, "size")
		assert_eq(_value(2, axis), 0.0, "hidden")
	assert_almost_eq(_value(1, Renderer.CUSTOM_AT), 0.7, 0.0001, "flash")
	assert_eq(_value(1, Renderer.CUSTOM_AT + 2), 1.0, "recoil")
	assert_eq(_value(1, Renderer.CUSTOM_AT + 3), 1.0, "normal brightness")
	assert_eq(_value(1, Renderer.COLOR_AT + 2), 0.0, "no one-shot clip")


func test_phase_wraps_before_it_becomes_a_half_float() -> void:
	_draw()
	var wrapped: Array[float] = [0.25, 0.5, 0.75]
	for i in 3:
		assert_almost_eq(_value(i, Renderer.CUSTOM_AT + 1), wrapped[i], 0.0001)
	_phase[0] = 0.0
	_draw()
	assert_eq(_value(0, Renderer.CUSTOM_AT + 1), 0.0, "a phase can be reset")
	_phase[0] = 0.25


func test_model_scale_and_brightness() -> void:
	_renderer.model_scale = 0.8
	var shade := PackedFloat32Array([0.4, 1.0, 1.0])
	_renderer.draw(
		3, _x, _z, _flash, _phase, _kick, _size, PackedByteArray(), PackedFloat32Array(), shade
	)
	assert_almost_eq(_value(1, 0), 0.4, 0.0001)
	assert_almost_eq(_value(0, Renderer.CUSTOM_AT + 3), 0.4, 0.0001)


func test_more_soldiers_than_room_are_left_out() -> void:
	var many := PackedFloat32Array()
	many.resize(CAPACITY + 5)
	_renderer.draw(CAPACITY + 5, many, many, many, many, many, many)
	assert_eq(_renderer.multimesh.visible_instance_count, CAPACITY)


func test_one_shot_clips_run_on_their_own_clock() -> void:
	var once := PackedByteArray([Renderer.ONCE_NONE, Renderer.ONCE_HIT, Renderer.ONCE_DEFEAT])
	var frame := PackedFloat32Array([0.0, 4.0, 500.0])
	_renderer.draw(3, _x, _z, _flash, _phase, _kick, _size, once, frame)
	var at := Renderer.COLOR_AT
	assert_eq(_value(0, at + 2), 0.0, "still running")
	assert_eq(_value(1, at), float(_bank.clips["Hit"]["row"]))
	assert_eq(_value(1, at + 1), 4.0)
	assert_eq(_value(1, at + 2), -1.0, "a hit leaves the legs to the loop")
	assert_eq(_value(2, at), float(_bank.clips["Defeat"]["row"]))
	assert_eq(_value(2, at + 1), 24.0, "a defeat stays on its last frame")
	assert_eq(_value(2, at + 2), 1.0)
	_draw()
	assert_eq(_value(2, at + 2), 0.0, "the slot is clean for the next soldier in it")


func test_one_shot_weights_blend_in_and_a_hit_blends_out() -> void:
	assert_eq(_renderer.once_weight(Renderer.ONCE_NONE, 3.0), 0.0)
	assert_eq(_renderer.once_weight(Renderer.ONCE_HIT, 0.0), 0.0)
	assert_eq(_renderer.once_weight(Renderer.ONCE_HIT, 3.0), 1.0)
	assert_eq(_renderer.once_weight(Renderer.ONCE_HIT, 8.0), 0.0)
	assert_eq(_renderer.once_weight(Renderer.ONCE_DEFEAT, 24.0), 1.0)
	assert_eq(_renderer.once_frames(Renderer.ONCE_HIT), 8)


func test_changing_the_clip_cross_fades() -> void:
	assert_eq(_renderer.clip(), "Idle")
	assert_eq(_param("fade"), 1.0, "nothing to fade from at first")
	_renderer.set_clip("RunAim", "RunAimKick")
	var aim: Dictionary = _bank.clips["RunAim"]
	var kick: Dictionary = _bank.clips["RunAimKick"]
	assert_eq(_param("clip_now"), Vector4(aim["row"], 15, kick["row"], 15))
	assert_eq(_param("clip_was"), Vector4(0, 48, 0, 48), "Idle, which has no recoil twin")
	assert_eq(_param("fade"), 0.0)
	assert_almost_eq(_renderer.clip_seconds(), 0.5, 0.0001)
	_renderer._process(Renderer.FADE_SECONDS * 0.5)
	assert_almost_eq(float(_param("fade")), 0.5, 0.01)
	_renderer._process(1.0)
	assert_eq(_param("fade"), 1.0)
	_renderer.set_clip("RunAim", "RunAimKick")
	assert_eq(_param("fade"), 1.0, "the same clip again changes nothing")


func test_a_change_during_a_fade_keeps_the_heavier_clip() -> void:
	_renderer.set_clip("Run")
	_renderer._process(Renderer.FADE_SECONDS * 0.2)
	_renderer.set_clip("Aim", "AimKick")
	assert_eq((_param("clip_was") as Vector4).x, 0.0, "Idle still had the larger share")
	_renderer.set_clip("Run", "", 0.0)
	assert_eq(_param("fade"), 1.0, "no seconds, no fade")


func test_an_unknown_clip_is_refused() -> void:
	_renderer.set_clip("Dance")
	assert_push_error("Dance")
	assert_eq(_renderer.clip(), "Idle")


func test_switches_and_statistics() -> void:
	_renderer.set_animated(false)
	_renderer.set_frame_blending(false)
	_renderer.set_normal_map(false)
	for key: String in ["animate", "between_frames", "use_normal_map"]:
		assert_eq(_param(key), false, key)
	var full := _renderer.stats()
	_renderer.set_half_textures(true)
	var half := _renderer.stats()
	assert_eq(full["texture_size"], 8)
	assert_eq(half["texture_size"], 4)
	assert_lt(half["texture_bytes"], full["texture_bytes"])
	assert_eq(full["triangles"], _bank.triangles)
	assert_eq(full["bone_texture_bytes"], _bank.texture_bytes())
	_renderer.set_half_textures(false)
	assert_eq(_param("base_map"), _bank.base_color)


func test_the_army_is_culled_as_one() -> void:
	assert_eq(_renderer.multimesh.instance_count, CAPACITY)
	assert_true(_renderer.custom_aabb.has_point(Vector3(4.5, 0.0, 6.0)))
	assert_true(_renderer.custom_aabb.has_point(Vector3(-4.5, 0.9, -100.0)))


func test_shadows_follow_the_soldiers() -> void:
	var shadows := Shadows.new()
	add_child_autofree(shadows)
	shadows.setup(CAPACITY)
	shadows.model_scale = 0.8
	shadows.draw(3, _x, _z, _size)
	assert_eq(shadows.multimesh.visible_instance_count, 3)
	var second := shadows.buffer().slice(Shadows.STRIDE, Shadows.STRIDE * 2)
	assert_almost_eq(second[0], 0.4, 0.0001)
	assert_eq(second[3], -2.0)
	assert_gt(second[7], 0.0, "just above the ground")
	assert_almost_eq(second[11], 0.5, 0.02)

extends Node
## Diagnostic app for the broken soldiers (P4-A6.1, P0): the game's own battle scene, played as
## usual, with a panel that switches how the soldiers are drawn. Prototype code: it is only in the
## APK of tools/art/export_prototype_apk.sh --diag, never in a game export.

const Soldiers := preload("res://prototypes/diag/diag_soldiers.gd")
const DiagPanel := preload("res://prototypes/diag/diag_panel.gd")
const Sheet := preload("res://prototypes/diag/diag_sheet.gd")
const BATTLE := preload("res://scenes/battle.tscn")
## Frames a new setting is drawn before its picture is taken.
const SETTLE_FRAMES := 4
## Flashes and dust play on in real time while the run stands still; let them end first.
const CLEAR_SECONDS := 0.8
## A new army has arrived and spread out by then.
const ARRIVE_SECONDS := 3.0
const ORIGINAL := "res://prototypes/infantry/r5/r5_preview.tscn"

var battle: BattleApp
var army: ArmyView
var soldiers: Soldiers
var panel: DiagPanel
var sheet: Sheet
var busy: bool = false

## While pictures are taken: the camera eases on in real time even when the run stands still.
var _held_camera: Transform3D
var _holds_camera: bool = false


func _ready() -> void:
	# After BattleApp, so the other drawings use the frame the game has just laid out.
	process_priority = 100
	battle = BATTLE.instantiate()
	add_child(battle)
	army = battle.get_node("BattleView/Army") as ArmyView
	soldiers = Soldiers.new()
	add_child(soldiers)
	soldiers.setup(army)
	panel = DiagPanel.new()
	add_child(panel)
	panel.setup(self)
	sheet = Sheet.new()
	add_child(sheet)
	set_msaa(true)
	# An idle run is lost within half a minute, and a lost run has no soldiers to compare.
	battle.invincible = true


func _process(_delta: float) -> void:
	if _holds_camera:
		get_viewport().get_camera_3d().global_transform = _held_camera
	soldiers.render()
	panel.refresh()


func set_msaa(on: bool) -> void:
	get_viewport().msaa_3d = Viewport.MSAA_2X if on else Viewport.MSAA_DISABLED


func has_msaa() -> bool:
	return get_viewport().msaa_3d != Viewport.MSAA_DISABLED


## The sim takes the army in its next step, so a finished run starts anew and a paused one goes on.
func set_army(count: int) -> void:
	if is_over():
		battle.start_run(RunConfig.Mode.BATTLE)
	set_frozen(false)
	battle._queued_army = Vector2i(count, 0)


func is_over() -> bool:
	return battle.world().phase in [SimWorld.Phase.LOST, SimWorld.Phase.WON]


func set_frozen(on: bool) -> void:
	battle.game_speed = 0.0 if on else 1.0


func is_frozen() -> bool:
	return battle.game_speed == 0.0


func set_stress(on: bool) -> void:
	battle.start_run(RunConfig.Mode.STRESS if on else RunConfig.Mode.BATTLE)


func is_stress() -> bool:
	return battle.world().mode == RunConfig.Mode.STRESS


func go_to_boss() -> void:
	if is_over():
		battle.start_run(RunConfig.Mode.BATTLE)
	set_frozen(false)
	battle._queued_boss = true


## The prototype as it was accepted, with its own lane, camera and army.
func open_original() -> void:
	get_tree().change_scene_to_file(ORIGINAL)


## Every mode with the settings as they are, of one and the same frozen moment. The game's own comes
## again at the end: what differs there is noise.
func compare_modes() -> void:
	var shots: Array = []
	for mode: Soldiers.Mode in Soldiers.Mode.values():
		shots.append([mode, soldiers.lite, has_msaa()])
	shots.append([Soldiers.Mode.FORMAL, soldiers.lite, has_msaa()])
	await _take(shots, false)


## The game's drawing, the prototype's and the likely fix with both models, with and without MSAA.
func compare_settings() -> void:
	var shots: Array = []
	for lite: bool in [false, true]:
		for msaa: bool in [false, true]:
			for mode: Soldiers.Mode in [
				Soldiers.Mode.FORMAL, Soldiers.Mode.PROTOTYPE, Soldiers.Mode.IN_FRAGMENT
			]:
				shots.append([mode, lite, msaa])
	await _take(shots, true)


func _take(shots: Array, name_settings: bool) -> void:
	if busy:
		return
	busy = true
	panel.visible = false
	if is_over():
		set_army(150)
		await get_tree().create_timer(ARRIVE_SECONDS).timeout
	var before := [soldiers.mode, soldiers.lite, has_msaa(), is_frozen()]
	set_frozen(true)
	sheet.show_busy()
	await get_tree().create_timer(CLEAR_SECONDS).timeout
	_held_camera = get_viewport().get_camera_3d().global_transform
	_holds_camera = true
	var heading := panel.device_lines()
	heading.append(_moment(before))
	sheet.start(heading)
	for shot: Array in shots:
		soldiers.lite = shot[1]
		soldiers.choose(shot[0])
		set_msaa(shot[2])
		for i in SETTLE_FRAMES:
			await RenderingServer.frame_post_draw
		var name := soldiers.title()
		if name_settings:
			name += " %s %s" % ["Lite" if shot[1] else "Std", "2×" if shot[2] else "關"]
		sheet.add(name, get_viewport().get_texture().get_image(), _army_on_screen())
	soldiers.lite = before[1]
	soldiers.choose(before[0])
	set_msaa(before[2])
	_holds_camera = false
	sheet.show_all()
	await sheet.closed
	set_frozen(before[3])
	panel.visible = true
	busy = false


func show_last_sheet() -> void:
	if not sheet.pictures.is_empty():
		sheet.show_all()


func _moment(before: Array) -> String:
	return (
		"%s, 士兵 %d 人 (畫出 %d), %s, MSAA %s"
		% [
			"壓力測試" if is_stress() else "正常遊戲",
			battle.world().soldier_count,
			army.mapper.frame.count,
			"Lite" if before[1] else "Standard",
			"2×" if before[2] else "關",
		]
	)


## The middle of the drawn army as a share of the screen.
func _army_on_screen() -> Vector2:
	var view := get_viewport()
	var middle := Vector3(army.mapper.frame.squad_x, 0.4, army.extent().y * 0.5)
	return view.get_camera_3d().unproject_position(middle) / view.get_visible_rect().size

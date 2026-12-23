extends Node3D
## What both environments of the R5-3 preview answer to (P4-A6.0-R5-3): the road scrolls at the
## game's speed, gates, enemies and the boss stand where the caller puts them, the boss's warnings
## lie on the ground and bullets fly. r5_lane.gd is the game as it looks now, r5_island.gd the
## approved showcase. Nothing here knows the sim's rules or draws a random number: the same calls
## with the same deltas give the same picture.
##
## Use: add to the tree, setup(battle), then each frame advance(delta) and the show_* / warn_*
## calls. What was shown stays until it is moved, hidden or clear()ed. set_active(false) hides the
## environment with its sky and light, so two of them can stand in one tree.

const Props := preload("res://prototypes/infantry/r5/r5_props.gd")
const Warnings := preload("res://prototypes/infantry/r5/r5_warnings.gd")
const Bullets := preload("res://prototypes/infantry/r5/r5_bullets.gd")
const Shadows := preload("res://prototypes/infantry/r5/r5_shadows.gd")

var battle: BattleDef
var registry: DataRegistry
## False stops the road (the clock of water, palms and warnings goes on).
var running: bool = true
## Metres the road has rolled towards the army since the start.
var scroll: float = 0.0
var clock: float = 0.0

var props: Props
var warnings: Warnings
var bullets: Bullets
var soldier_shadows: Shadows
var world_environment: WorldEnvironment
var sun: DirectionalLight3D

var _environment: Environment


## The registry is read from data/ when the caller has none at hand.
func setup(battle_def: BattleDef, data: DataRegistry = null) -> void:
	registry = data if data != null else DataRegistry.load_dir()
	battle = battle_def
	_environment = _make_environment()
	world_environment = WorldEnvironment.new()
	world_environment.environment = _environment
	add_child(world_environment)
	sun = _make_sun()
	add_child(sun)
	_build_scenery()
	soldier_shadows = Shadows.new()
	soldier_shadows.name = "SoldierShadows"
	add_child(soldier_shadows)
	soldier_shadows.setup(SoldierStore.CAPACITY)
	props = _make_props()
	props.name = "Props"
	add_child(props)
	props.setup(registry)
	warnings = Warnings.new()
	warnings.name = "Warnings"
	add_child(warnings)
	warnings.setup(registry)
	bullets = Bullets.new()
	bullets.name = "Bullets"
	add_child(bullets)
	bullets.setup(registry.units[battle.squad_unit], _streaks())
	set_scroll(0.0)


func set_active(on: bool) -> void:
	visible = on
	world_environment.environment = _environment if on else null
	sun.visible = on


## Moves everything that moves by itself: the road while `running`, water, palms, the boss's steps,
## the warnings' pulse, bullets and flashes. `delta` 0 freezes the picture.
func advance(delta: float) -> void:
	clock += delta
	if running:
		set_scroll(scroll + battle.scroll_speed * delta)
	props.advance(delta)
	warnings.advance(delta)
	bullets.advance(delta)
	_animate()


## Puts the road at an exact place, so a picture can be taken twice.
func set_scroll(metres: float) -> void:
	scroll = metres
	_place_road()


## A row of two gates at `z`. `left` and `right` are the numbers on them (+25, -10); the kinds are
## GateEffect.Kind and decide the text and the colour. `slot` 0 or 1: two rows can stand at once.
func show_gate(
	z: float,
	left: float,
	right: float,
	slot: int = 0,
	left_kind: int = GateEffect.Kind.COUNT,
	right_kind: int = GateEffect.Kind.COUNT
) -> void:
	props.show_gate(slot, z, left, right, left_kind, right_kind)


func hide_gate(slot: int = 0) -> void:
	props.hide_gate(slot)


## Enemies at these places, facing the army. `flash` 0..1 per enemy, or empty.
func show_enemies(
	x: PackedFloat32Array, z: PackedFloat32Array, flash: PackedFloat32Array = PackedFloat32Array()
) -> void:
	props.show_enemies(x, z, flash)


## The boss with its middle at `pos` (y 0), posed by boss_pose().
func show_boss(pos: Vector3, pose: BossPose) -> void:
	props.show_boss(pos, pose)
	warnings.set_boss(pos)


func hide_boss() -> void:
	props.hide_boss()


## The game's own BossPose for an act of the boss (Warnings.Act) `progress` 0..1 through it. `side`
## is its sideways speed in metres a second, for the lean while it walks.
func boss_pose(act: int, progress: float = 0.0, side: float = 0.0) -> BossPose:
	return warnings.boss_pose(act, progress, side)


## The boss's charge lane, from the boss to behind the army; `progress` 0..1 through the warning,
## below 0 hides it.
func warn_charge(x: float, width: float, progress: float) -> void:
	warnings.warn_charge(x, width, progress)


## A jump's landing circle; `progress` 0..1 through the warning, from 1 on the boss is in the air,
## below 0 hides it.
func warn_circle(x: float, z: float, radius: float, progress: float) -> void:
	warnings.warn_circle(x, z, radius, progress)


## The flash of a charge that arrived, or of a landing. They end the warning of their kind.
func strike_charge(x: float, width: float) -> void:
	warnings.strike_charge(x, width)


func strike_circle(x: float, z: float, radius: float) -> void:
	warnings.strike_circle(x, z, radius)


## Contact shadows under the caller's soldiers; `size` is the soldier's model scale. The game has
## none, so they are only drawn when asked for.
func show_soldier_shadows(
	n: int, x: PackedFloat32Array, z: PackedFloat32Array, size: float = 1.0
) -> void:
	soldier_shadows.draw(n, x, z, size)


## Takes away every gate, enemy, boss, warning, bullet and shadow. The road stays where it is.
func clear() -> void:
	props.clear()
	warnings.clear()
	bullets.clear()
	soldier_shadows.clear()


# --- what an environment brings itself -----------------------------------------------------------


func _make_environment() -> Environment:
	return Environment.new()


func _make_sun() -> DirectionalLight3D:
	return DirectionalLight3D.new()


func _make_props() -> Props:
	return Props.new()


## Whether bullets are drawn as streaks instead of the game's plain boxes.
func _streaks() -> bool:
	return false


func _build_scenery() -> void:
	pass


func _place_road() -> void:
	pass


func _animate() -> void:
	pass

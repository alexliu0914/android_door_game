class_name Haptics
extends RefCounted
## Phone vibration (GAME_DESIGN.md 10, DECISIONS.md D18). The only place that calls the device,
## so everything else tests the pattern, not the buzz. `enabled` is the settings switch (P3-5).

## Duration in milliseconds (x) and strength 0..1 (y) of the buzz for passing a gate.
const GATE_POSITIVE := Vector2(28.0, 0.55)
const GATE_NEGATIVE := Vector2(45.0, 0.8)
## A multiplier is the big moment of a run: longer and full strength.
const GATE_MULTIPLY := Vector2(90.0, 1.0)
## A crate or a seal broke: a light tap.
const BREAK := Vector2(22.0, 0.45)
## The boss's charge knocked soldiers out: heavier than any gate.
const CHARGE_HIT := Vector2(140.0, 1.0)
## The boss's smash knocked soldiers out: a short, heavy thump (P4-A2).
const SMASH_HIT := Vector2(110.0, 1.0)
## The boss changed phase (GAME_DESIGN.md 10: a big buzz) or died.
const BOSS_PHASE := Vector2(220.0, 1.0)
const BOSS_DEFEATED := Vector2(320.0, 1.0)
## The emergency reinforcement arrived (P4-A5): two thirds of a phase change, not a hit.
const RESCUE := Vector2(150.0, 0.8)

## Set by the app from GameSettings.vibration.
static var enabled: bool = true


static func gate_pattern(kind: int, value: float) -> Vector2:
	if kind == GateEffect.Kind.MULTIPLY:
		return GATE_MULTIPLY
	return GATE_POSITIVE if GateText.is_positive(kind, value) else GATE_NEGATIVE


## Returns whether the device was asked to buzz (false while switched off).
static func vibrate(pattern: Vector2) -> bool:
	if not enabled:
		return false
	# A no-op on desktop and in headless runs.
	Input.vibrate_handheld(int(pattern.x), pattern.y)
	return true

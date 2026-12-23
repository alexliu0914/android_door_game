class_name GameSettings
extends RefCounted
## The player's settings (P3-5, GAME_DESIGN.md 11): drag sensitivity, master volume, phone
## vibration and damage numbers. Owned by the app and handed to whoever applies them; kept in
## memory only until P6's SaveStore stores them. Setters clamp, and emit changed only when the
## value really changed.

signal changed

## How much the picture costs (P4-A6.1, D35). HIGH: the Standard soldiers with 2x MSAA.
## PERFORMANCE: the Lite soldiers without it. The player's choice only; nothing switches it during
## a battle.
enum Quality { HIGH, PERFORMANCE }

const SENSITIVITY_MIN := 0.5
const SENSITIVITY_MAX := 2.0

## Multiplies how far the squad moves per pixel dragged.
var sensitivity: float = 1.0:
	set(value):
		var v := clampf(value, SENSITIVITY_MIN, SENSITIVITY_MAX)
		if v != sensitivity:
			sensitivity = v
			changed.emit()
## 0..1 on the master bus.
var master_volume: float = 1.0:
	set(value):
		var v := clampf(value, 0.0, 1.0)
		if v != master_volume:
			master_volume = v
			changed.emit()
var vibration: bool = true:
	set(value):
		if value != vibration:
			vibration = value
			changed.emit()
var damage_numbers: bool = true:
	set(value):
		if value != damage_numbers:
			damage_numbers = value
			changed.emit()
var quality: Quality = Quality.HIGH:
	set(value):
		if value != quality:
			quality = value
			changed.emit()

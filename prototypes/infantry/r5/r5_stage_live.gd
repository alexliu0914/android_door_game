extends "res://prototypes/infantry/r5/r5_scenarios.gd"
## A scenario played on the army as it stands, from the buttons for the boss and the gate: nobody
## is put back to the start, and as soon as the thumb moves the squad the timeline lets go of it.
## A gate then counts for the side the squad is on.

## Set by join(): the army was not reset, so the player's own squad goes through the gate.
var _joined: bool = false


## Instead of begin(): starts the timeline and leaves the soldiers where they are.
func join(army: Army) -> void:
	_joined = true
	time = 0.0
	_next = 0
	army.real.firing = shooting
	army.ground_speed = _registry.battle.scroll_speed if running else 0.0


func joined() -> bool:
	return _joined


## The player steers from here on.
func let_go() -> void:
	_path.clear()


func _play(army: Army, event: Dictionary, cues: Array[Dictionary]) -> void:
	if _joined and event["do"] == Do.GATE_PASSED and army.frame.squad_x < 0.0:
		var lost := mini(-GATE_LOSS, army.real_count())
		army.real.pick_front(lost)
		army.bury()
		cues.append({"do": Do.GATE_PASSED, "gain": -lost})
		return
	super(army, event, cues)

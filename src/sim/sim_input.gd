class_name SimInput
extends RefCounted
## The only input of one sim step. Bots, replays and the touch adapter all produce this.

## Squad displacement along x for this step, in metres.
var lateral: float = 0.0
## Debug command: enemies to spawn this step (deferred like any spawn when the store is full).
var spawn_enemies: int = 0
## Debug command: spawn a gate row this step (BATTLE mode only; waits if the store is full).
var spawn_gate_row: bool = false
## Debug command: end the level's run-up and start the boss fight now.
var skip_to_boss: bool = false
## Debug command: soldiers take no damage during this step.
var invincible: bool = false
## Debug commands (P4-A): force the boss's next attacks (BossAttack.Force), and keep it from
## approaching or strafing between attacks.
var boss_attack: int = 0
var boss_hold: bool = false


func clear_commands() -> void:
	lateral = 0.0
	spawn_enemies = 0
	spawn_gate_row = false
	skip_to_boss = false

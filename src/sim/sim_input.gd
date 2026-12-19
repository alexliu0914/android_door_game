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
## Debug command (P4-A3): the boss-fight aim limit in degrees instead of battle.json's; -1 keeps
## the data's. Held like boss_hold, not cleared each step.
var boss_aim_deg: float = -1.0
## Debug commands (P4-A2), for one step: drop the boss to the start of this phase (-1: no), and
## move the fight's clock on to these seconds (-1: no).
var boss_phase_to: int = -1
var boss_time_to: float = -1.0
## Debug command (P4-A5), for one step: the army becomes exactly this many squad units on the
## field and in the reserve (ArmyOps.debug_set); -1 leaves it alone.
var army_field: int = -1
var army_reserve: int = -1


func clear_commands() -> void:
	lateral = 0.0
	spawn_enemies = 0
	spawn_gate_row = false
	skip_to_boss = false
	boss_phase_to = -1
	boss_time_to = -1.0
	army_field = -1
	army_reserve = -1

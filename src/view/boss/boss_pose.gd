class_name BossPose
extends RefCounted
## How the boss's body is posed this frame (P4-A, presentation only): stepping with a bob while
## it walks, leaning into a strafe, pressing down and leaning forward as it winds up a charge,
## crouching before a jump, flying in an arc, and sagging while it recovers. Computed from the
## boss readout alone, so the sim never knows about it.

## Peak height of a jump's arc.
const JUMP_HEIGHT := 4.5
## How far the body sinks (share of its height) at the end of each wind-up.
const JUMP_CROUCH := 0.3
const CHARGE_CROUCH := 0.18
## Forward lean (radians) at the end of a charge's wind-up and while charging.
const CHARGE_LEAN := 0.35
## Sideways lean (radians) at full strafe speed.
const STRAFE_LEAN := 0.14
const STRAFE_FULL_SPEED := 3.0
## Each stomp lifts the body this much at walking pace, this many stomps a second.
const STEP_BOB := 0.14
const STEP_RATE := 2.4
const WALK_PACE := 1.5
## Stretch at the top of the arc and sag at the start of a recovery.
const JUMP_STRETCH := 0.12
const RECOVER_SAG := 0.14
const RECOVER_SECONDS := 0.5
## The smash (P4-A2): rearing up and back while it warns, then slammed forward and down.
const SMASH_REAR_LIFT := 0.8
const SMASH_REAR_LEAN := -0.4
const SMASH_STRETCH := 0.14
const SMASH_SLAM_LEAN := 0.45
const SMASH_SLAM_SAG := 0.25

## Metres above the ground.
var lift: float = 0.0
## Share of its height the body is pressed down by; negative stretches it.
var squash: float = 0.0
## Lean towards the squad (+z) and sideways (rotation about z), in radians.
var pitch: float = 0.0
var roll: float = 0.0
## 0..1 through a warning, for the strip, the circle and the body colour.
var urgency: float = 0.0


## `speed` is how fast the boss moved over the last step (m/s); `clock` is the view's own time.
static func of(boss: BossReadout, speed: float, clock: float) -> BossPose:
	var pose := BossPose.new()
	if not boss.active:
		return pose
	match boss.state:
		BossSim.State.TELEGRAPH:
			var total := maxf(boss.telegraph_total, 1e-3)
			pose.urgency = 1.0 - clampf(boss.telegraph_left / total, 0.0, 1.0)
			if boss.attack_kind == BossAttack.Kind.JUMP:
				pose.squash = JUMP_CROUCH * pose.urgency
			elif boss.attack_kind == BossAttack.Kind.SMASH:
				pose.lift = SMASH_REAR_LIFT * pose.urgency
				pose.pitch = SMASH_REAR_LEAN * pose.urgency
				pose.squash = -SMASH_STRETCH * pose.urgency
			else:
				pose.squash = CHARGE_CROUCH * pose.urgency
				pose.pitch = CHARGE_LEAN * pose.urgency
		BossSim.State.CHARGE:
			pose.pitch = CHARGE_LEAN
		BossSim.State.JUMP:
			var arc := sin(PI * boss.jump_progress)
			pose.lift = JUMP_HEIGHT * arc
			pose.squash = -JUMP_STRETCH * arc
		BossSim.State.RECOVER:
			var left := clampf(boss.recover_left / RECOVER_SECONDS, 0.0, 1.0)
			pose.squash = RECOVER_SAG * left
			if boss.attack_kind == BossAttack.Kind.SMASH:
				pose.pitch = SMASH_SLAM_LEAN * left
				pose.squash = SMASH_SLAM_SAG * left
		_:
			_walk(pose, boss, speed, clock)
	return pose


static func _walk(pose: BossPose, boss: BossReadout, speed: float, clock: float) -> void:
	var pace := clampf(speed / WALK_PACE, 0.0, 1.0)
	pose.lift = STEP_BOB * pace * absf(sin(clock * PI * STEP_RATE))
	# Leaning into the move: a positive roll tips the top towards -x.
	pose.roll = -STRAFE_LEAN * clampf(boss.vx / STRAFE_FULL_SPEED, -1.0, 1.0)

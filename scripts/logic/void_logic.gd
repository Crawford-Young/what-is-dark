class_name VoidLogic
extends RefCounted
## Pace-leash pursuit with a stall catch (4.1 spec §6.1, rulings W1-R7/W1-R8;
## supersedes the fixed-creep model). Moving player: the void advances at the
## player's own progress rate plus a correction toward the posture-scaled
## trail target, the total clamped to [0, PACE_CAP] — ordinary play is paced
## at the target, sustained speed above PACE_CAP pulls away for real. Stalled
## player: the catch branch closes at CATCH_RATE x CATCH_MULT[posture],
## ignoring the target. A stale/backward player-rate sample (swallow setback,
## loop respawn writing .progress directly) reads as a stall and advances at
## most CATCH_RATE * delta — bounded by construction.
## All values are placeholders feel-gated at 4.1a and tuned at 4.z.
## Survivability is structural: the void catches only through the stall
## branch, STALL_EPS sits below walking speed, and every target is > 0.

## Founding posture table, split per W1-R8: TARGET_MULT shifts the trailing
## target (glance visibly buys distance at any speed); CATCH_MULT scales the
## stall catch (ratios preserved from the shipped 6.0 / 2.2 / 0.7 speeds).
const TARGET_MULT := {
	Posture.AWAY: 1.0,
	Posture.GLANCING: 1.5,
	Posture.FACING: 2.5,
}
const CATCH_MULT := {
	Posture.AWAY: 1.0,
	Posture.GLANCING: 0.37,
	Posture.FACING: 0.12,
}
const CATCH_RATE := 9.0           ## m/s stall catch, AWAY
const PACE_CAP := 25.0            ## m/s — between RUN_SPEED 11 and the 35.45 top speed
const CORRECTION_GAIN := 0.5      ## 1/s of trail error
const STALL_EPS := 2.0            ## m/s — below walking speed; the catch-branch threshold
const TRAIL_TARGET_LOOP0 := 60.0  ## m (4.z tunes)
const TRAIL_TARGET_PLATEAU := 25.0
const OPENING_END := 150.0        ## m of loop-0 progress kept pursuit-free
const RESET_GAP := 18.0

var progress: float
var _last_player_progress := 0.0
var _has_rate_sample := false


func _init(start_progress: float = 0.0) -> void:
	progress = start_progress


static func trail_target(loop: int) -> float:
	return lerpf(TRAIL_TARGET_LOOP0, TRAIL_TARGET_PLATEAU, ErosionLogic.world_scale(loop))


func advance(player_progress: float, posture: int, delta: float, loop: int = 0) -> void:
	var player_rate := 0.0
	if _has_rate_sample and delta > 0.0:
		player_rate = (player_progress - _last_player_progress) / delta
	_last_player_progress = player_progress
	_has_rate_sample = true
	if loop == 0 and player_progress < OPENING_END:
		return  # onboarding: the opening stretch of loop 0 is pursuit-free
	var rate: float
	if player_rate < STALL_EPS:
		rate = CATCH_RATE * CATCH_MULT[posture]
	else:
		var target: float = trail_target(loop) * TARGET_MULT[posture]
		var error := (player_progress - progress) - target
		rate = clampf(player_rate + CORRECTION_GAIN * error, 0.0, PACE_CAP)
	progress += rate * delta


func has_caught(player_progress: float) -> bool:
	return progress >= player_progress


func reset_behind(marker_progress: float) -> void:
	progress = marker_progress - RESET_GAP
	_has_rate_sample = false


func limit_behind(marker_progress: float, gap: float) -> void:
	progress = minf(progress, marker_progress - gap)
	_has_rate_sample = false

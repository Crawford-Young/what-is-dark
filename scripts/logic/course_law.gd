class_name CourseLaw
extends RefCounted
## The course's laws as pure arithmetic. Every threshold that CAN be derived from a
## shipped constant IS derived here, so a movement retune moves the laws with it.

const EPS := 0.001
const METHOD_TOLERANCE := 0.10  ## box-read vs ray-grid agreement: 2x the 0.05 m ray step
const MIN_SPAN := 0.05  ## below this two surfaces abut; not a span at all

## Flat-jump airtime and the reach it buys at RUN_SPEED. 2*v/g is the up-and-down time
## of a jump landing at its launch height; apex is v^2/2g.
const AIRTIME := 2.0 * SourceMove.JUMP_SPEED / SourceMove.GRAVITY
const FLAT_REACH := SourceMove.RUN_SPEED * AIRTIME
const JUMP_APEX := SourceMove.JUMP_SPEED * SourceMove.JUMP_SPEED / (2.0 * SourceMove.GRAVITY)

## The measured top speed, m/s — a capture figure, not a derivation: phase-4 design spec
## (`docs/games/what-is-dark/specs/2026-07-28-phase4-ten-minute-lap-design.md`, §2.2 "Barriers
## are sized against carried speed") and the W1 verb-labs spec §6.1 (`PACE_CAP` sits below it).
const TOP_SPEED := 35.45
## The run-up a barrier is held to: seconds of perfect air strafing from `TOP_SPEED`, up to the
## landing. Circling in the air adds up to `AIR_CAP`² to the squared speed every tick, with no cap,
## so any bound is a choice. 15 s is the longest run-up a scripted rider was measured at (60 m/s at
## the lip at best), and perfect strafing for that long is above it. The run starts at the top speed
## because a new loop keeps the rider's velocity.
##
## The bound is the route's, not the floor's. A small floor does cap circling, but a rider hops from
## floor to floor without losing speed, so the floor before a barrier doesn't bound what they arrive
## with: speed built on any earlier floor counts. Where a barrier has only small floors before it,
## that is on the safe side.
const RUN_UP := 15.0

const CHASM_GROWTH_MAX := 1.5  ## m per loop
const CHASM_PLATEAU_MAX := 7.5  ## m at plateau — hard fairness ceiling under FLAT_REACH
const CHASM_RUNOUT_MIN := 3.0  ## m of FULL-WIDTH solid floor past the far lip (issue #23)
const STAGGERED_GROWTH := 1.0  ## m per loop — hole length in metres = loop number
const MAX_UNBROKEN_SHELL := 25.0  ## m; the wall-jump chain must never buy a zone skip
const MAX_PRECISION_CHAIN := 3  ## ruling #7: consecutive void-punished precision jumps


static func span_ok_bare_run(span: float) -> bool:
	return span <= FLAT_REACH + EPS


## A barrier is a gap built NOT to be crossed (#23 kitchen ruling), so it holds only while crossing
## it takes more speed than a run-up builds (#26). `drop` runs from the highest place on the near
## floor down to the far lip, positive when the landing is lower: on a floor that falls toward its
## lip a rider can jump from further back, higher up. `span` still starts at the lip, so such a
## floor is judged as if its full height stood there, on the safe side by the distance back to it.
##
## What it covers is one kind of run, and nothing else:
## - the speed comes from `TOP_SPEED` and at most `RUN_UP` of air strafing, on any floors, and from
##   nothing else on the way;
## - riders jump from the near floor itself, which is level or falls toward its lip, or from a level
##   block or higher floor they landed on before it, and touch nothing until the far one;
## - they land on the floor the span ends on, or on one they can jump on to it from.
## Two more laws fail a barrier for what stands around it (`CourseSweep`, off what `CourseAudit`
## finds):
## - `barrier_ramp`: a `surf_ramp` before the barrier, whatever its size, since it turns height into
##   speed on top of the strafing;
## - `barrier_block`: something riders can get onto by walking and jumping, near enough to cross
##   from, or a part of the far edge easier to reach than the span says. This same law judges each
##   jump, as a level one from every height they can stand at.
##
## A barrier of any other shape can pass here and still be crossed, with no finding: fly it with the
## real player. This is the one list of known limits, and it isn't complete.
## What the two laws don't read:
## - whatever riders who fall short can wall-jump up, or hop on to a wall from: a box near the far
##   lip, or a post in the gap. Tag every box near a barrier `ride=False` in the builder, and fly
##   it. Off an untagged tower beside the edge, 73 to 84 of 200 crossed at 72.85 m/s; off the same
##   one tagged, none. A `ride_wall` near the far lip carries them too, and can't be tagged;
## - a ramp without the `surf_ramp` role, such as a 45° `prop`, and one after the barrier;
## - walls and ceilings, as blocks or as floors, and any collider that isn't a box;
## - the way onto a block or over the gap by wall ride, wall jump or surf ramp.
## What they read on the safe side: nothing stands in a rider's way, one floor under another is
## landed on, the fall rule takes nobody, and a slope counts up to 0.25 m lower than it is.
## What is known to beat the law:
## - circling for longer than `RUN_UP`;
## - wall kicks on the run-up, each up to +36 on the squared speed (the kitchen's doors start before
##   the lip, and a rider on them is on the wall ride);
## - an edge clipped at speed, which throws riders up instead of stopping them. Of 1,500 sent at a
##   0.2 m step on the near lip at 72.85 m/s, 13 crossed 99.8 m, 2 crossed 115.8 m, none 123.8 m.
##   A box 3.5, 4 or 5 m under the far lip, set back 8 to 12 m, does it too, tagged or not: off
##   those 9, 8 and 1 of 300 crossed;
## - a short near floor just past another gap, which does the same to those who fall just short of
##   it: on one 8 m long, thrown up at about 34 m/s, 9 of 1,000 crossed;
## - a near floor or a block that climbs toward the lip. The jump off it is judged as level, from
##   its height alone, so leave more room there than the law asks;
## - a far floor that falls away from its lip (crossed from a tilt of 12°, not at 11°): its end face
##   leans back and lifts a rider who falls short. `barrier_block` reads how far down and back the
##   floor goes, not that lift, so leave more room there too.
##
## The 15 s end at the landing: the flight is part of them, so on such a run a rider is never faster
## than `run_up_speed()` on the way over. The other reading, 15 s before the lip and perfect
## strafing over the gap as well, comes to 76.10 m on paper for the kitchen's 76 m gap and its 4 m
## drop. In flights off the real player none crossed it from 72.85 to 73.45 m/s at the lip: the
## slowest that did left at 73.55 strafing, and at 74.45 flying straight.
static func barrier_holds(span: float, drop: float, capsule_diameter: float) -> bool:
	return barrier_speed(span, drop, capsule_diameter) > run_up_speed() + EPS


## `TOP_SPEED` plus `RUN_UP` of perfect air strafing, ≈72.85 m/s at 120 physics ticks a second. Not
## a limit on riders: surf ramps, wall kicks and longer circling go past it.
static func run_up_speed() -> float:
	var gain := SourceMove.AIR_CAP * SourceMove.AIR_CAP * Engine.physics_ticks_per_second
	return sqrt(TOP_SPEED * TOP_SPEED + gain * RUN_UP)


## The speed that crosses a barrier, held from the lip to the landing: the gap, less a
## radius of the body past each lip, over the airtime of a jump that lands `drop` lower. INF where
## no speed does, the landing being out of a jump's reach (≈3.03 m over the take-off).
##
## The airtime is the player's own, a tick at a time, and three terms are for what flights did
## beyond a point's jump. The body's round underside catches a lip its feet are below (up to
## 0.39 m), allowed for as a radius of drop. A held jump can fire on two ticks running at a lip,
## which lifts the arc by one more tick of `JUMP_SPEED`. The last tick is the landing's own. The
## allowance is fitted, not derived: it stood 0.4–1.0 m over the widest gap crossed flying straight
## at 35, 72.85 and 100 m/s, with drops from −2.95 to 8 m.
static func barrier_speed(span: float, drop: float, capsule_diameter: float) -> float:
	var g := SourceMove.GRAVITY
	var fall := drop + climb_reach(capsule_diameter)
	if fall < 0.0:
		return INF
	var airtime := (_jump_rise() + sqrt(2.0 * g * fall)) / g
	return (span - capsule_diameter) / (airtime + 1.0 / Engine.physics_ticks_per_second)


## How high over the take-off a jump can still land, at any speed: ≈3.03 m for the player's body.
## The top of a jump flown a tick at a time, plus `barrier_speed`'s two allowances, the body's catch
## and the second tick of a held jump.
static func climb_reach(capsule_diameter: float) -> float:
	var rise := _jump_rise()
	return (
		rise * rise / (2.0 * SourceMove.GRAVITY) + capsule_diameter * 0.5
		+ SourceMove.JUMP_SPEED / Engine.physics_ticks_per_second
	)


## The speed of the smooth jump that flies the player's own, a tick at a time.
static func _jump_rise() -> float:
	return SourceMove.JUMP_SPEED + SourceMove.GRAVITY * 0.5 / Engine.physics_ticks_per_second


static func required_entry_speed(span: float) -> float:
	return span / AIRTIME


static func span_ok_carried(span: float, entry_speed: float) -> bool:
	return entry_speed * AIRTIME + EPS >= span


## Ground accel tops out at RUN_SPEED, so a declared entry speed above it is a premise
## about an upstream SOURCE (kick, surf exit, kicker) — never about running faster.
static func ground_entry_speed_ok(entry_speed: float) -> bool:
	return entry_speed <= SourceMove.RUN_SPEED + EPS


static func chasm_gap(per_loop: float, loop: int) -> float:
	return per_loop * float(loop)


static func chasm_growth_ok(per_loop: float) -> bool:
	return per_loop <= CHASM_GROWTH_MAX + EPS


static func chasm_plateau_ok(per_loop: float, plateau_loop: int) -> bool:
	var gap := chasm_gap(per_loop, plateau_loop)
	return gap <= CHASM_PLATEAU_MAX + EPS and gap < FLAT_REACH


static func chasm_runout_ok(solid_past_lip: float) -> bool:
	return solid_past_lip >= CHASM_RUNOUT_MIN - EPS


static func precision_chain_ok(consecutive: int) -> bool:
	return consecutive <= MAX_PRECISION_CHAIN


## Issues #34 / #28 are forward-looking rules: the stretch is legal, and has no room for
## another gap. A current-state harness cannot emit "do not add one" — it emits "this
## stretch is at the cap", which is the same information a later wave needs.
static func precision_chain_at_cap(consecutive: int) -> bool:
	return consecutive == MAX_PRECISION_CHAIN


static func staggered_hole_length_ok(length: float, loop: int) -> bool:
	return absf(length - STAGGERED_GROWTH * float(loop)) <= 0.05


static func shell_segment_ok(length: float) -> bool:
	return length <= MAX_UNBROKEN_SHELL + EPS


const RAMP_MIN_DEG := 38.0  ## mirrors Player.FLOOR_LIMIT_DEG — shallower reads as floor.
## Asserted equal in the test rather than referenced, so this module keeps no dependency
## on a node script.
const RAMP_TARGET_MIN_DEG := 45.0
const RAMP_TARGET_MAX_DEG := 55.0
const RAMP_PATH_MIN := 12.0  ## m of ramp path — T3 surf-table design floor
const SURF_ETA := 0.95  ## design efficiency; clean ride 0.98-1.0, sloppy floor 0.92
const SURF_TRANSFER_FACTOR_MAX := 0.9  ## T3: 0.85 on a chain's first run, 0.9 on the second
const RIDE_EXTENT_MARGIN := 1.0
## Issue #16's level press-kick reach, derived: airtime 2*8.63/35.2 = 0.4903 s at RUN_SPEED.
const LEVEL_KICK_REACH := (
	SourceMove.RUN_SPEED * 2.0 * WallrunLogic.WALL_JUMP_VY / SourceMove.GRAVITY
)


static func sink_over_ride(length: float, along_speed: float) -> float:
	return absf(WallrunLogic.SINK_CAP) * length / along_speed


static func required_wall_extent(entry_height: float, length: float, along_speed: float) -> float:
	return entry_height + sink_over_ride(length, along_speed) + RIDE_EXTENT_MARGIN


static func ride_extent_ok(
	extent: float, entry_height: float, length: float, along_speed: float
) -> bool:
	return extent + EPS >= required_wall_extent(entry_height, length, along_speed)


static func ride_entry_speed_ok(along_speed: float) -> bool:
	return along_speed > WallrunLogic.MIN_FORWARD_SPEED


## T3 law: exit = eta * sqrt(v_in^2 + 2*g*drop). The table's 70.4 is 2*GRAVITY.
static func surf_exit_speed(entry_speed: float, drop: float, eta: float = SURF_ETA) -> float:
	return eta * sqrt(entry_speed * entry_speed + 2.0 * SourceMove.GRAVITY * drop)


## Transfer gaps take the HORIZONTAL component, never total speed (spec 5.1). A kicker
## restores the flat arc (issue #12), so there the two are equal; any other exit needs a
## measured value, and the sweep WARNs when one is absent rather than guessing.
static func exit_horizontal_speed(
	exit_total: float, kicker_terminated: bool, declared_h: float
) -> float:
	return exit_total if kicker_terminated else declared_h


static func transfer_span_ok(
	span: float, exit_h_speed: float, factor: float = SURF_TRANSFER_FACTOR_MAX
) -> bool:
	return exit_h_speed * AIRTIME * factor + EPS >= span


static func transfer_factor_ok(factor: float) -> bool:
	return factor <= SURF_TRANSFER_FACTOR_MAX + EPS


static func ramp_angle_ok(angle_deg: float) -> bool:
	return angle_deg > RAMP_MIN_DEG + EPS


static func ramp_in_target_band(angle_deg: float) -> bool:
	return angle_deg >= RAMP_TARGET_MIN_DEG - EPS and angle_deg <= RAMP_TARGET_MAX_DEG + EPS


static func ramp_path_ok(path_length: float) -> bool:
	return path_length >= RAMP_PATH_MIN - EPS


static func ramp_never_rideable(normal_y: float) -> bool:
	return absf(normal_y) > WallrunLogic.RIDE_MAX_NORMAL_Y


## drop follows the collector convention (`course_audit.gd` `_spans`): drop = near.top −
## far.top, POSITIVE when the far lip sits BELOW the kick. Only the level case has a
## measured law; a descending span is legal and audited by its declared drop. An
## ascending span (negative drop) is harder than level and stays under the law.
static func level_kick_span_ok(span: float, drop: float) -> bool:
	if drop > EPS:
		return true
	return span <= LEVEL_KICK_REACH + EPS


## Issue #23's standing remediation: gap and width are audited JOINTLY, because the
## compound case is what kills. Neither half fails alone — an 8.3 m gap is legal (under
## FLAT_REACH) and a 1.6 m strip is legal (over the capsule floor); landing one on the
## other at plateau is the case that needs a human ruling. Hence WARN, not FAIL.
const COMPOUND_GAP_FRACTION := 0.9  ## of FLAT_REACH = 7.48 m
const COMPOUND_WIDTH_MAX := 5.0  ## m of landing width
const LANDING_WIDTH_CAPSULE_FACTOR := 2.0


## The hard floor: a landing narrower than two capsule diameters is not a landing.
## capsule_diameter is READ from the player scene by the collector, never hardcoded.
static func landing_width_ok(width: float, capsule_diameter: float) -> bool:
	return width + EPS >= LANDING_WIDTH_CAPSULE_FACTOR * capsule_diameter


static func compound_landing(span: float, landing_width: float) -> bool:
	return (
		span >= COMPOUND_GAP_FRACTION * FLAT_REACH - EPS
		and landing_width <= COMPOUND_WIDTH_MAX + EPS
	)

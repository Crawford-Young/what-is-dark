extends GutTest
## Pace-leash pursuit (4.1 spec §6.1, W1-R7/W1-R8). Every test that calls `advance` states its
## loop AND its start progress: `advance` short-circuits on loop 0 below OPENING_END, so a test
## started inside the opening stretch passes with the model deleted (R2 #5).

const DT := 1.0 / 120.0
const TICKS_PER_S := 120

var _t := 0.0  ## player clock, runs on across _run calls within one test


func before_each() -> void:
	_t = 0.0


## Steps `v` for two priming ticks, then `ticks` measured ticks, at DT; `pos_fn.call(t)` supplies
## player progress. Priming matters: the first `advance` on a fresh instance (or after a reset)
## has no rate sample and takes the stall branch unconditionally, so a leash-rate window that
## included it would read high (R3 M4). Returns the void progress at the window start and the
## gap (player - void) after every measured tick.
func _run(v: VoidLogic, ticks: int, pos_fn: Callable, posture: int, loop: int) -> Dictionary:
	for i in range(2):
		_tick(v, pos_fn, posture, loop)
	var start := v.progress
	var gaps: Array[float] = []
	for i in range(ticks):
		gaps.append(_tick(v, pos_fn, posture, loop))
	return {"start": start, "gaps": gaps}


func _tick(v: VoidLogic, pos_fn: Callable, posture: int, loop: int) -> float:
	var player: float = pos_fn.call(_t)
	v.advance(player, posture, DT, loop)
	_t += DT
	return player - v.progress


func _parked(at: float) -> Callable:
	return func(_time: float) -> float: return at


func _moving(from: float, speed: float) -> Callable:
	return func(t: float) -> float: return from + speed * t


func _mean(values: Array) -> float:
	var total := 0.0
	for x in values:
		total += x
	return total / values.size()


func test_stall_catch_away_runs_at_catch_rate_regardless_of_gap() -> void:
	for void_start in [300.0, 490.0]:
		var v := VoidLogic.new(void_start)
		var r := _run(v, TICKS_PER_S, _parked(500.0), Posture.AWAY, 2)
		assert_almost_eq(v.progress - r["start"], VoidLogic.CATCH_RATE, 0.1,
			"stall catch ignores the target (gap %.0f)" % (500.0 - void_start))


func test_stall_catch_rate_is_ordered_by_posture() -> void:
	var rates := {}
	for posture in [Posture.FACING, Posture.GLANCING, Posture.AWAY]:
		_t = 0.0
		var v := VoidLogic.new(300.0)
		var r := _run(v, TICKS_PER_S, _parked(500.0), posture, 2)
		rates[posture] = v.progress - r["start"]
	assert_almost_eq(rates[Posture.FACING], 9.0 * 0.12, 0.05, "FACING catch")
	assert_almost_eq(rates[Posture.GLANCING], 9.0 * 0.37, 0.05, "GLANCING catch")
	assert_almost_eq(rates[Posture.AWAY], 9.0, 0.1, "AWAY catch")
	assert_true(rates[Posture.FACING] < rates[Posture.GLANCING], "facing catches slowest")
	assert_true(rates[Posture.GLANCING] < rates[Posture.AWAY], "away catches fastest")


func test_pull_away_above_pace_cap_is_real() -> void:
	var v := VoidLogic.new(200.0 - VoidLogic.trail_target(0))
	var gaps: Array[float] = _run(v, 3 * TICKS_PER_S, _moving(200.0, 30.0), Posture.AWAY, 0)["gaps"]
	for i in range(1, gaps.size()):
		if gaps[i] <= gaps[i - 1]:
			fail_test("gap shrank at tick %d: %.4f -> %.4f" % [i, gaps[i - 1], gaps[i]])
			return
	var growth := gaps[-1] - gaps[-1 - TICKS_PER_S]
	assert_almost_eq(growth, 30.0 - VoidLogic.PACE_CAP, 0.2, "pulls away at player rate - PACE_CAP")


func test_clean_lap_rate_cannot_outrun_the_leash() -> void:
	var v := VoidLogic.new(200.0)
	var gaps: Array[float] = _run(v, 45 * TICKS_PER_S, _moving(350.0, 21.8), Posture.AWAY, 0)["gaps"]
	var target := VoidLogic.trail_target(0)
	assert_almost_eq(_mean(gaps.slice(-10 * TICKS_PER_S)), target, 5.0, "final 10 s paced at the target")
	var converged := false
	for i in range(gaps.size()):
		if absf(gaps[i] - target) <= 5.0:
			converged = true
		elif converged:
			fail_test("gap diverged after convergence at tick %d: %.3f" % [i, gaps[i]])
			return
	assert_true(converged, "gap converged to the target")


func test_moving_player_is_never_caught() -> void:
	var target := VoidLogic.trail_target(0)
	var v := VoidLogic.new(200.0 - target)
	var void_before := v.progress
	var gaps: Array[float] = _run(v, 30 * TICKS_PER_S, _moving(200.0, 5.0), Posture.AWAY, 0)["gaps"]
	assert_gt(gaps.min(), target - 1.0, "a moving player holds the trail gap")
	assert_gt(v.progress, void_before, "the void moved (not the opening-stretch exemption)")
	assert_true(VoidLogic.STALL_EPS <= 0.25 * SourceMove.RUN_SPEED,
		"the catch never fires during ordinary ground traversal")
	for loop in range(10):
		assert_gt(VoidLogic.trail_target(loop) * VoidLogic.TARGET_MULT[Posture.FACING], 0.0,
			"loop %d target > 0" % loop)


func test_glance_recedes_the_void_at_speed() -> void:
	var target := VoidLogic.trail_target(0)
	var v := VoidLogic.new(200.0 - target)
	var pos_fn := _moving(200.0, 15.0)
	var glancing: Array[float] = _run(v, 10 * TICKS_PER_S, pos_fn, Posture.GLANCING, 0)["gaps"]
	for i in range(1, glancing.size()):
		if glancing[i] <= glancing[i - 1]:
			fail_test("glancing gap shrank at tick %d" % i)
			return
	assert_almost_eq(glancing[-1], target * VoidLogic.TARGET_MULT[Posture.GLANCING], 1.0,
		"glance opens the gap toward 60 x 1.5")
	var away: Array[float] = _run(v, 10 * TICKS_PER_S, pos_fn, Posture.AWAY, 0)["gaps"]
	for i in range(1, away.size()):
		if away[i] >= away[i - 1]:
			fail_test("away gap grew at tick %d" % i)
			return
	assert_almost_eq(away[-1], target, 1.0, "looking away re-closes toward 60")


func test_opening_stretch_of_loop_zero_is_pursuit_free() -> void:
	var v := VoidLogic.new(0.0)
	_run(v, TICKS_PER_S, _parked(100.0), Posture.AWAY, 0)
	assert_eq(v.progress, 0.0, "loop 0 below OPENING_END: the void holds")
	var past := VoidLogic.new(0.0)
	_run(past, TICKS_PER_S, _parked(VoidLogic.OPENING_END + 1.0), Posture.AWAY, 0)
	assert_gt(past.progress, 0.0, "past OPENING_END the void moves")
	var later_loop := VoidLogic.new(0.0)
	_run(later_loop, TICKS_PER_S, _parked(100.0), Posture.AWAY, 1)
	assert_gt(later_loop.progress, 0.0, "the exemption is loop-0-only")


func test_trail_target_ramps_to_plateau() -> void:
	assert_eq(VoidLogic.trail_target(0), 60.0)
	assert_eq(VoidLogic.trail_target(ErosionLogic.PLATEAU_LOOP), 25.0)
	for loop in range(ErosionLogic.PLATEAU_LOOP):
		assert_gt(VoidLogic.trail_target(loop), VoidLogic.trail_target(loop + 1), "loop %d > %d" % [loop, loop + 1])
	assert_eq(VoidLogic.trail_target(9), 25.0, "clamped past plateau")


func test_stall_boundary_switches_branch_at_stall_eps() -> void:
	var gap := VoidLogic.trail_target(2) * VoidLogic.TARGET_MULT[Posture.AWAY]
	var slow := VoidLogic.new(300.0 - gap)
	var r := _run(slow, TICKS_PER_S, _moving(300.0, VoidLogic.STALL_EPS - 0.1), Posture.AWAY, 2)
	assert_almost_eq(slow.progress - r["start"], VoidLogic.CATCH_RATE, 0.1, "below STALL_EPS: catch branch")
	_t = 0.0
	var fast := VoidLogic.new(300.0 - gap)
	r = _run(fast, TICKS_PER_S, _moving(300.0, VoidLogic.STALL_EPS + 0.1), Posture.AWAY, 2)
	assert_almost_eq(fast.progress - r["start"], VoidLogic.STALL_EPS + 0.1, 0.1, "above STALL_EPS: leash at player rate")


## Pinned exactly, not bounded: a no-op step (model deleted) or a stale negative rate routed to
## the leash branch (clamped to 0) both sit inside a [0, bound] window.
func test_setback_advances_exactly_one_catch_tick() -> void:
	var v := VoidLogic.new(250.0)
	_run(v, TICKS_PER_S, _moving(300.0, 20.0), Posture.AWAY, 2)
	v.reset_behind(100.0)
	var before := v.progress
	# Direct call, NOT _run: priming would re-establish the sample reset_behind just cleared (R4 m2).
	v.advance(100.0, Posture.AWAY, DT, 2)
	assert_almost_eq(v.progress - before, VoidLogic.CATCH_RATE * DT, 0.000001, "swallow setback")
	# Loop respawn writes .progress directly, keeping the stale sample: a hugely negative rate.
	v.progress = -20.0
	before = v.progress
	v.advance(0.0, Posture.AWAY, DT, 3)
	assert_almost_eq(v.progress - before, VoidLogic.CATCH_RATE * DT, 0.000001, "loop respawn")


## The respawn lands AHEAD of the stale sample here, so a kept sample would read as a sprint and
## take the leash branch (PACE_CAP); a cleared one takes the stall branch.
func test_reset_and_limit_clear_the_rate_sample() -> void:
	for clear in [
		func(v: VoidLogic) -> void: v.reset_behind(300.0),
		func(v: VoidLogic) -> void: v.limit_behind(300.0, 6.0),
	]:
		_t = 0.0
		var v := VoidLogic.new(250.0)
		_run(v, TICKS_PER_S, _moving(300.0, 20.0), Posture.AWAY, 2)
		clear.call(v)
		var before := v.progress
		v.advance(1000.0, Posture.AWAY, DT, 2)
		assert_almost_eq(v.progress - before, VoidLogic.CATCH_RATE * DT, 0.000001, "first step after a reset is a stall")


func test_leash_rate_never_runs_backward() -> void:
	# Loop 2, player moving above STALL_EPS with the void far inside the target: the
	# correction is negative enough to drive the raw rate below 0 for ~7 s.
	var v := VoidLogic.new(299.0)
	var pos_fn := _moving(300.0, 5.0)
	var r := _run(v, TICKS_PER_S, pos_fn, Posture.AWAY, 2)
	assert_almost_eq(v.progress - r["start"], 0.0, 0.000001, "rate clamps at 0, the void holds")
	# Past the clamp boundary (gap 46 - 5 / CORRECTION_GAIN = 36 m, reached ~7 s in) the raw
	# rate turns positive and the leash moves the void again: gap ~42 m here, rate ~3.5 m/s.
	_run(v, 8 * TICKS_PER_S, pos_fn, Posture.AWAY, 2)
	r = _run(v, TICKS_PER_S, pos_fn, Posture.AWAY, 2)
	assert_gt(v.progress - r["start"], 1.0, "past the boundary the leash moves the void again")


func test_has_caught_at_or_past_player() -> void:
	var v := VoidLogic.new(10.0)
	assert_true(v.has_caught(10.0))
	assert_true(v.has_caught(9.0))
	assert_false(v.has_caught(11.0))


func test_reset_behind_leaves_gap() -> void:
	var v := VoidLogic.new(50.0)
	v.reset_behind(25.0)
	assert_almost_eq(v.progress, 7.0, 0.0001)


func test_reset_behind_goes_negative_at_first_marker() -> void:
	var v := VoidLogic.new(50.0)
	v.reset_behind(0.0)
	assert_almost_eq(v.progress, -18.0, 0.0001)


func test_limit_behind_caps_void_at_least_gap_behind_marker() -> void:
	var v := VoidLogic.new(50.0)
	v.limit_behind(40.0, 6.0)
	assert_almost_eq(v.progress, 34.0, 0.0001, "void ahead of the cap is pulled back to marker - gap")


func test_limit_behind_never_moves_void_forward() -> void:
	var v := VoidLogic.new(10.0)
	v.limit_behind(40.0, 6.0)
	assert_almost_eq(v.progress, 10.0, 0.0001, "void already behind the cap is left where it is")

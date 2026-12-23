extends GutTest
## The obstacle lab's answer (issue #26) on rides built tick by tick: each row clean, clipped or
## fallen at, and a touch told from a rider's own steering.

const Maker := preload("res://tests/fixtures/ride_maker.gd")
const STRAIGHT := "SPEED-COST"
const VOID := "HS-1 PILLAR-1"
const TICK := 1.0 / 120.0
const GRAVITY_STEP := SourceMove.GRAVITY * TICK

var _lab: RideLab


func before_all() -> void:
	_lab = LabSurvey.of("obstacle-lab")


## A ride set down at `start`, `x` across from the lane's middle and `z` along it.
func _ride(start: String, x: float, z: float, y := 0.0) -> Maker:
	var ride := Maker.new(_lab.place, Vector3.ZERO)
	_down(ride, start, x, z, y)
	return ride


func _down(ride: Maker, start: String, x: float, z: float, y := 0.0) -> void:
	ride.at = Vector3(_lab.stations[start].x + x, y, z)


## `metres` straight down the lane.
func _go(ride: Maker, start: String, metres: float, speed: float, on_floor := 0) -> void:
	ride.go(ride.at + Vector3(0, 0, -metres), speed, {"station": start, "on_floor": on_floor})


## Falls from where they are, keeping `velocity`, until under the kill plane.
func _drop(ride: Maker, start: String, velocity: Vector3) -> void:
	while ride.at.y > _lab.place.fall_y - 0.1:
		velocity.y -= GRAVITY_STEP
		ride.at += velocity * TICK
		ride.stay(TICK, velocity, {"station": start})


## One tick that stops them `short` of where `before` would take them, leaving `after`.
func _hit(ride: Maker, start: String, before: Vector3, after: Vector3, went := 0.5) -> void:
	ride.at += before * TICK * went
	ride.stay(TICK, after, {"station": start})


func _tries(ride: Maker) -> Array[Dictionary]:
	return RideObstacle.tries(ride.trail(), _lab)


func _hows(ride: Maker) -> Array:
	return _tries(ride).map(func(one: Dictionary) -> String: return one["how"])


func test_a_row_ridden_through_is_clean() -> void:
	var ride := _ride(STRAIGHT, 2.25, -30.0)
	_go(ride, STRAIGHT, 15.0, 18.0)
	var tries := _tries(ride)
	assert_eq(tries.size(), 1)
	assert_eq([tries[0]["lane"]["label"], tries[0]["how"]], ["PILLAR-1", RideObstacle.CLEAN])
	assert_almost_eq(float(tries[0]["speed"]), 18.0, 0.01)


func test_a_run_that_stops_short_of_the_row_is_no_try() -> void:
	var ride := _ride(STRAIGHT, 2.25, -30.0)
	_go(ride, STRAIGHT, 9.0, 18.0)
	assert_eq(_tries(ride).size(), 0)


## Stopped dead by the screen's face, round to the slot and through: the speed kept is the lowest.
func test_a_hit_on_the_face_is_a_clip_with_the_speed_before_and_after() -> void:
	var ride := _ride(STRAIGHT, 0.0, -30.0)
	_go(ride, STRAIGHT, 9.3, 18.0)
	_hit(ride, STRAIGHT, Vector3(0, 0, -18), Vector3.ZERO, 0.3)
	ride.go(ride.at + Vector3(2.25, 0, 0), 9.0, {"station": STRAIGHT})
	_go(ride, STRAIGHT, 3.0, 11.0)
	var tries := _tries(ride)
	assert_eq(_hows(ride), [RideObstacle.CLIPPED])
	assert_almost_eq(float(tries[0]["before"]), 18.0, 0.01)
	assert_almost_eq(float(tries[0]["after"]), 0.0, 0.01)


## The face reached on the tick's very end: they moved as fast as the row says, only the speed
## along the lane is gone, by more than any key sheds.
func test_a_hit_that_costs_no_way_shows_in_the_speed() -> void:
	var ride := _ride(STRAIGHT, 0.0, -30.0)
	_go(ride, STRAIGHT, 9.35, 18.0)
	_hit(ride, STRAIGHT, Vector3(0, 0, -18), Vector3.ZERO, 0.0)
	assert_true(_tries(ride)[0]["touched"])


## Pressing back in the air sheds up to 1.875 m/s a tick and moves them just as their speed says.
func test_pressing_back_is_no_clip() -> void:
	var ride := _ride(STRAIGHT, 2.25, -39.0)
	var speed := 18.0
	while speed > 6.0:
		speed -= SourceMove.AIR_ACCEL * SourceMove.AIR_CAP * TICK
		ride.at.z -= speed * TICK
		ride.stay(TICK, Vector3(0, 0, -speed), {"station": STRAIGHT})
	_go(ride, STRAIGHT, 3.0, speed)
	assert_eq(_hows(ride), [RideObstacle.CLEAN])


## A landing beside the screen only stops the fall; one up on a sill is the screen.
func test_a_landing_on_the_floor_is_no_clip_and_one_on_a_sill_is() -> void:
	for up: float in [0.0, 1.5]:
		var ride := _ride(STRAIGHT, 2.25, -39.0, up + 0.05)
		_go(ride, STRAIGHT, 0.6, 18.0)
		ride.at += Vector3(0, -0.05, -0.15)
		ride.stay(TICK, Vector3(0, 0, -18), {"station": STRAIGHT, "on_floor": 1})
		_go(ride, STRAIGHT, 3.0, 18.0)
		assert_eq(_hows(ride), [RideObstacle.CLIPPED if up > 0.0 else RideObstacle.CLEAN], str(up))


## The straight's side wall runs up to the screen: riding along it is not the screen.
func test_a_touch_of_the_side_wall_before_the_screen_is_no_clip() -> void:
	for wall in [true, false]:
		var ride := _ride(STRAIGHT, 3.84 if wall else 3.0, -39.23)
		_go(ride, STRAIGHT, 0.05, 6.0)
		ride.at += Vector3(0.01, 0, -0.05)
		ride.stay(TICK, Vector3(0, 0, -6), {"station": STRAIGHT})
		_go(ride, STRAIGHT, 3.0, 6.0)
		assert_eq(_hows(ride), [RideObstacle.CLEAN if wall else RideObstacle.CLIPPED])


func test_over_the_void_only_the_far_floor_ends_a_row() -> void:
	var ride := _ride(VOID, 2.25, -30.0)
	_go(ride, VOID, 10.0, 17.0)
	assert_eq(_hows(ride), [RideLab.UNFINISHED], "past the near lip, over the void")
	_go(ride, VOID, 4.0, 17.0)
	assert_eq(_hows(ride), [RideLab.UNFINISHED], "over the far floor, not on it")
	_go(ride, VOID, 1.0, 17.0, 1)
	assert_eq(_hows(ride), [RideObstacle.CLEAN])
	assert_true(_tries(ride)[0]["lane"]["void"])


func test_a_fall_says_whether_the_screen_was_touched_first() -> void:
	var ride := _ride(VOID, 0.0, -30.0)
	_go(ride, VOID, 9.3, 18.0)
	_hit(ride, VOID, Vector3(0, 0, -18), Vector3.ZERO)
	_drop(ride, VOID, Vector3.ZERO)
	_down(ride, VOID, 2.25, -30.0)
	_go(ride, VOID, 7.2, 4.0)
	_drop(ride, VOID, Vector3(0, 0, -4))
	_down(ride, VOID, 0.0, 0.0)
	_go(ride, VOID, 1.0, 18.0)
	var tries := _tries(ride)
	assert_eq(_hows(ride), [RideObstacle.FELL, RideObstacle.FELL])
	assert_eq(tries.map(func(one: Dictionary) -> bool: return one["touched"]), [true, false])
	assert_almost_eq(float(tries[1]["speed"]), 4.0, 0.01)


## They look over the edge and step back: no try was made.
func test_back_on_the_near_floor_is_no_try() -> void:
	var ride := _ride(VOID, 0.0, -36.0)
	_go(ride, VOID, 1.5, 5.0)
	ride.go(ride.at + Vector3(0, 0, 3), 5.0, {"station": VOID, "on_floor": 1})
	assert_eq(_tries(ride).size(), 0)


## Their middle is past the lip, but they still stand on it, hop there or not.
func test_standing_at_the_lip_is_no_try() -> void:
	var lip: float = _lab.lanes.filter(
		func(lane: Dictionary) -> bool: return lane["void"])[0]["near"]
	var ride := _ride(VOID, 0.0, lip + 3.0)
	_go(ride, VOID, 3.2, 5.0, 1)
	assert_eq(_tries(ride).size(), 0)
	ride.stay(0.4, Vector3.ZERO, {"station": VOID})
	ride.stay(0.4, Vector3.ZERO, {"station": VOID, "on_floor": 1})
	assert_eq(_tries(ride).size(), 0, "a hop on the spot")
	_go(ride, VOID, 1.0, 5.0)
	assert_eq(_hows(ride), [RideLab.UNFINISHED], "off it now")
	assert_almost_eq(float(_tries(ride)[0]["speed"]), 5.0, 0.01)


## The lip's own face holds them close to it all the way down.
func test_a_fall_right_at_the_lip_is_a_try() -> void:
	var lip: float = _lab.lanes.filter(
		func(lane: Dictionary) -> bool: return lane["void"])[0]["near"]
	var ride := _ride(VOID, 0.0, lip + 3.0)
	_go(ride, VOID, 3.3, 2.0, 1)
	_drop(ride, VOID, Vector3.ZERO)
	assert_eq(_hows(ride), [RideObstacle.FELL])


func test_on_the_straight_the_floor_runs_on_to_the_screen() -> void:
	var ride := _ride(STRAIGHT, 0.0, -30.0)
	_go(ride, STRAIGHT, 9.4, 18.0, 1)
	assert_eq(_hows(ride), [RideLab.UNFINISHED])


## One run goes past row after row, and the lab moves the start on as they land.
func test_a_run_counts_every_row_it_passes_from_its_own_start_on() -> void:
	var ride := _ride("HS-2 HURDLE-3", 0.0, -45.0)
	_go(ride, "HS-2 HURDLE-3", 35.0, 20.0, 1)
	_go(ride, "HS-3 ARCH-1", 27.0, 20.0, 1)
	var labels := _tries(ride).map(func(one: Dictionary) -> String: return one["lane"]["label"])
	assert_eq(labels, ["HURDLE-3", "ARCH-1"])


func test_a_restart_at_the_screen_is_a_clip() -> void:
	var ride := _ride(STRAIGHT, 0.0, -30.0)
	_go(ride, STRAIGHT, 9.3, 18.0)
	_hit(ride, STRAIGHT, Vector3(0, 0, -18), Vector3.ZERO)
	_down(ride, STRAIGHT, 0.0, 0.0, _lab.stations[STRAIGHT].y)
	_go(ride, STRAIGHT, 5.0, 18.0)
	assert_eq(_hows(ride), [RideObstacle.CLIPPED])
	assert_false(_tries(ride)[0]["past"])


func test_the_lines_say_the_counts_then_the_rows_that_went_wrong() -> void:
	var ride := _ride(STRAIGHT, 2.25, -30.0)
	_go(ride, STRAIGHT, 15.0, 18.0)
	_down(ride, STRAIGHT, 2.25, -30.0)
	_go(ride, STRAIGHT, 15.0, 16.0)
	_down(ride, STRAIGHT, 0.0, -60.0)
	_go(ride, STRAIGHT, 9.3, 18.0)
	_hit(ride, STRAIGHT, Vector3(0, 0, -18), Vector3(0, 0, -6))
	_go(ride, STRAIGHT, 3.0, 6.0)
	_down(ride, VOID, 0.0, -30.0)
	_go(ride, VOID, 9.3, 15.0)
	_hit(ride, VOID, Vector3(0, 0, -15), Vector3.ZERO)
	_drop(ride, VOID, Vector3.ZERO)
	var lines := RideObstacle.lines(ride.trail(), _lab)
	assert_eq(lines, [
		"The openings: 4 tries at 3 rows: 2 clean, 1 clipped, 1 fell (1 touched the screen).",
		"HURDLE-3 on the straight: 1 clipped (18.0 to 6.0 m/s, 1.5 m under an opening).",
		"PILLAR-1 over the void: 1 fell (15.0 m/s at the edge, 15.0 to 0.0 m/s on the screen, 1.6 m beside an opening).",
		"Clean every time: PILLAR-1 on the straight (2, between 16.0 and 18.0 m/s).",
		"Why does not show: a misread opening and a failed jump look the same.",
	] as Array[String])


func test_backing_off_after_a_touch_keeps_the_clip() -> void:
	var ride := _ride(STRAIGHT, 0.0, -30.0)
	_go(ride, STRAIGHT, 9.3, 18.0)
	_hit(ride, STRAIGHT, Vector3(0, 0, -18), Vector3.ZERO, 0.3)
	_go(ride, STRAIGHT, -4.0, 5.0)
	ride.go(ride.at + Vector3(2.25, 0, 0), 9.0, {"station": STRAIGHT})
	_go(ride, STRAIGHT, 8.0, 11.0)
	assert_eq(_hows(ride), [RideObstacle.CLIPPED])


func test_a_clean_ride_has_nothing_to_explain() -> void:
	var ride := _ride(STRAIGHT, 2.25, -30.0)
	_go(ride, STRAIGHT, 15.0, 18.0)
	assert_eq(RideObstacle.lines(ride.trail(), _lab), [
		"The openings: 1 try at 1 row: 1 clean.",
		"Clean every time: PILLAR-1 on the straight (1, 18.0 m/s).",
	] as Array[String])


func test_many_clips_at_a_row_give_the_average() -> void:
	var ride := _ride(STRAIGHT, 0.0, -30.0)
	for i in 4:
		if i > 0:
			ride.at = Vector3(ride.at.x, 0.0, -30.0)
			_down(ride, STRAIGHT, 0.0, -30.0)
		_go(ride, STRAIGHT, 9.3, 18.0)
		_hit(ride, STRAIGHT, Vector3(0, 0, -18), Vector3(0, 0, -3.0 * i), 0.3)
		_go(ride, STRAIGHT, 3.0, 12.0)
	assert_has(RideObstacle.lines(ride.trail(), _lab),
		"PILLAR-1 on the straight: 4 clipped (18.0 to 4.5 m/s on average).")


func test_a_ride_that_reached_no_row_says_so() -> void:
	var ride := _ride(STRAIGHT, 0.0, 0.0)
	_go(ride, STRAIGHT, 5.0, 18.0)
	assert_eq(RideObstacle.lines(ride.trail(), _lab), ["The openings: no row reached."] as Array[String])


func test_the_report_answers_the_lab() -> void:
	var ride := _ride(STRAIGHT, 2.25, -30.0)
	_go(ride, STRAIGHT, 15.0, 18.0)
	var lines := RideReport.lines("obstacle-lab_x.csv", ride.text(), null, LabSurvey.of)
	assert_eq(lines[1], "The openings: 1 try at 1 row: 1 clean.")


## Hit the screen and pressed R, N, or stopped the ride: three clips, each with its speeds.
func test_a_clip_is_told_however_the_run_ends() -> void:
	var ride := _ride(STRAIGHT, 0.0, -30.0)
	for before: float in [18.0, 11.0]:
		_go(ride, STRAIGHT, 9.3, before)
		_hit(ride, STRAIGHT, Vector3(0, 0, -before), Vector3.ZERO)
		ride.stay(0.1, Vector3.ZERO, {"station": STRAIGHT, "on_floor": 1})
		_down(ride, STRAIGHT, 1.0, -30.0)
	_down(ride, VOID, 0.0, -30.0)
	_go(ride, VOID, 9.3, 15.0)
	_hit(ride, VOID, Vector3(0, 0, -15), Vector3.ZERO)
	assert_eq(RideObstacle.lines(ride.trail(), _lab), [
		"The openings: 3 tries at 2 rows: 3 clipped.",
		"PILLAR-1 on the straight: 2 clipped (18.0 to 0.0 m/s, 1.6 m beside an opening;"
			+ " 11.0 to 0.0 m/s, 0.6 m beside an opening), never past it.",
		"PILLAR-1 over the void: 1 clipped (15.0 to 0.0 m/s, 1.6 m beside an opening), never past it.",
		"Why does not show: a misread opening and a failed jump look the same.",
	] as Array[String])


func test_a_restart_on_the_way_down_is_a_fall() -> void:
	var ride := _ride(VOID, 2.25, -30.0)
	_go(ride, VOID, 7.2, 4.0)
	ride.go(ride.at + Vector3(0, -3, -0.5), 12.0, {"station": VOID})
	_down(ride, VOID, 2.25, -30.0)
	assert_eq(_hows(ride), [RideObstacle.FELL])


## They hit the first row, walked back and went over the edge behind the start.
func test_a_fall_off_the_start_of_the_floor_is_no_row_s() -> void:
	for touches: bool in [true, false]:
		var ride := _ride(STRAIGHT, 0.0, -30.0)
		if touches:
			_go(ride, STRAIGHT, 9.3, 11.0)
			_hit(ride, STRAIGHT, Vector3(0, 0, -11), Vector3.ZERO)
		ride.go(Vector3(0, 0, 6), 11.0, {"station": STRAIGHT, "on_floor": 1})
		_drop(ride, STRAIGHT, Vector3(0, 0, 11))
		assert_eq(_hows(ride), [RideObstacle.CLIPPED] if touches else [])
		assert_has(RideObstacle.lines(ride.trail(), _lab),
			"Falls at no row: 1 off the start of the floor.")


func test_a_fall_off_the_far_end_is_no_row_s() -> void:
	var ride := _ride("HS-6 ARCH-PILLAR", 2.9, -180.0)
	_go(ride, "HS-6 ARCH-PILLAR", 12.0, 18.0)
	_go(ride, "HS-6 ARCH-PILLAR", 60.0, 18.0, 1)
	_drop(ride, "HS-6 ARCH-PILLAR", Vector3(0, 0, -18))
	assert_eq(_hows(ride), [RideObstacle.CLEAN])
	assert_has(RideObstacle.lines(ride.trail(), _lab), "Falls at no row: 1 off the end of the floor.")


## Over it clean, then back off the far floor into the same void, against the screen's back.
func test_a_fall_into_a_void_already_passed_counts() -> void:
	var ride := _ride(VOID, 2.25, -30.0)
	_go(ride, VOID, 15.0, 17.0)
	_go(ride, VOID, 1.0, 17.0, 1)
	ride.go(Vector3(_lab.stations[VOID].x, 0, -46), 11.0, {"station": VOID, "on_floor": 1})
	ride.go(Vector3(ride.at.x, 0, -43.1), 11.0, {"station": VOID, "on_floor": 1})
	ride.go(Vector3(ride.at.x, 0, -40.7), 11.0, {"station": VOID})
	_hit(ride, VOID, Vector3(0, 0, 11), Vector3.ZERO)
	_drop(ride, VOID, Vector3.ZERO)
	var tries := _tries(ride)
	assert_eq(_hows(ride), [RideObstacle.CLEAN, RideObstacle.FELL])
	assert_eq(tries.map(func(one: Dictionary) -> bool: return one["back"]), [false, true])
	assert_string_contains("\n".join(RideObstacle.lines(ride.trail(), _lab)),
		"1 fell going back (11.0 m/s at the edge, 11.0 to 0.0 m/s on the screen, 1.6 m beside an opening).")


func test_riding_back_and_through_again_is_a_second_try() -> void:
	var ride := _ride(STRAIGHT, 2.25, -30.0)
	_go(ride, STRAIGHT, 15.0, 18.0)
	_go(ride, STRAIGHT, -15.0, 18.0)
	_go(ride, STRAIGHT, 15.0, 18.0)
	assert_eq(_hows(ride), [RideObstacle.CLEAN, RideObstacle.CLEAN], "the clean way back is none")


func test_a_fall_past_the_screen_is_told_from_one_before_it() -> void:
	var ride := _ride(VOID, 2.25, -30.0)
	_go(ride, VOID, 12.0, 8.0)
	_drop(ride, VOID, Vector3.ZERO)
	assert_has(RideObstacle.lines(ride.trail(), _lab),
		"PILLAR-1 over the void: 1 fell (8.0 m/s at the edge, never touched the screen, past it).")


## Rows lost on the way, one or more: gravity and the keys go on in them.
func test_rows_missing_in_free_flight_are_no_touch() -> void:
	for lost: int in [1, 2, 6]:
		var ride := _ride(VOID, 2.25, -30.0)
		_go(ride, VOID, 9.0, 17.0)
		_lose(ride, lost, Vector3(1.5, -2, -17))
		_go(ride, VOID, 6.0, 17.0, 1)
		assert_eq(_hows(ride), [RideObstacle.CLEAN], "%d rows lost" % lost)


func test_braking_across_missing_rows_is_no_touch() -> void:
	var ride := _ride(STRAIGHT, 2.25, -30.0)
	_go(ride, STRAIGHT, 9.2, 18.0)
	_lose(ride, 3, Vector3(0, 0, -18), Vector3.BACK)
	_go(ride, STRAIGHT, 5.0, 10.0)
	assert_eq(_hows(ride), [RideObstacle.CLEAN])


## Under the floor they drift on, but where they went down is what counts.
func test_a_fall_before_the_screen_stays_one() -> void:
	var ride := _ride(VOID, 2.25, -30.0)
	_go(ride, VOID, 7.5, 9.0)
	_drop(ride, VOID, Vector3(0, 0, -9))
	assert_has(RideObstacle.lines(ride.trail(), _lab),
		"PILLAR-1 over the void: 1 fell (9.0 m/s at the edge, never touched the screen).")


func test_a_touch_across_a_missing_row_still_shows() -> void:
	var ride := _ride(STRAIGHT, 0.0, -30.0)
	_go(ride, STRAIGHT, 9.25, 18.0)
	ride.tick += 1
	_hit(ride, STRAIGHT, Vector3(0, 0, -18), Vector3.ZERO)
	assert_eq(_hows(ride), [RideObstacle.CLIPPED])


func test_rows_missing_at_the_screen_are_said() -> void:
	var ride := _ride(STRAIGHT, 2.25, -30.0)
	_go(ride, STRAIGHT, 9.0, 18.0)
	_lose(ride, 13, Vector3(0, 0, -18))
	_go(ride, STRAIGHT, 5.0, 18.0)
	assert_eq(_hows(ride), [RideObstacle.CLEAN])
	assert_has(RideObstacle.lines(ride.trail(), _lab),
		"Rows are missing at the screen in 1 of these tries: a touch there would not show.")


## `lost` ticks nobody wrote down, steering hard `to` one side.
func _lose(ride: Maker, lost: int, velocity: Vector3, to := Vector3.RIGHT) -> void:
	for i in lost + 1:
		velocity += to * SourceMove.AIR_ACCEL * SourceMove.AIR_CAP * TICK + Vector3.DOWN * GRAVITY_STEP
		ride.at += velocity * TICK
	ride.at.y = maxf(ride.at.y, 0.0)
	ride.tick += lost
	ride.stay(TICK, velocity, {"station": VOID if ride.at.x > 20.0 else STRAIGHT})

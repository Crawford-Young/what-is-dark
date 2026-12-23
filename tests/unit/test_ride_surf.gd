extends GutTest
## The surf lab's answer (issue #26) on rides built tick by tick: which runs finished a lane of
## joins, how fast they came in and went out, how long they were off the ramp, and sharp against
## rounded lanes of the same angle.

const Maker := preload("res://tests/fixtures/ride_maker.gd")
const SHARP := "A-5°"
const ROUND := "AR-5°"
const TICK := 1.0 / 120.0
const GRAVITY_STEP := SourceMove.GRAVITY * TICK
const ACROSS := 3.0  ## metres beside the spine the rider rides
const FEET := 0.24  ## a rider's feet over the face they lean on

var _lab: RideLab


func before_all() -> void:
	_lab = LabSurvey.of("surf-lab")


func _lane(label: String) -> Dictionary:
	return _lab.lanes.filter(func(lane: Dictionary) -> bool: return lane["label"] == label)[0]


func _first_join(label: String) -> float:
	var join: Dictionary = _lane(label)["joins"][0]
	return (join["from"] + join["to"]) / 2.0


func _end(label: String) -> float:
	return (_lane(label)["spine"][-1] as Vector3).z


## Where a rider stands on the face of `label` at `z`, `across` from its spine.
func _on(label: String, z: float, across := ACROSS) -> Vector3:
	var spine: Array[Vector3] = _lane(label)["spine"]
	var side: Vector3 = _lane(label)["side"]
	for i in range(1, spine.size()):
		if z >= spine[i].z or i == spine.size() - 1:
			var y := lerpf(spine[i - 1].y, spine[i].y, inverse_lerp(spine[i - 1].z, spine[i].z, z))
			return Vector3(spine[i].x + across, y - across * side.y / side.x + FEET, z)
	return Vector3.ZERO


func _ride(label: String) -> Maker:
	var ride := Maker.new(_lab.place, Vector3.ZERO)
	_down(ride, label)
	return ride


## Set down at the top of the lane.
func _down(ride: Maker, label: String) -> void:
	ride.at = _on(label, (_lane(label)["spine"][0] as Vector3).z)


## Down the face to `z`, bend by bend.
func _go(ride: Maker, label: String, z: float, speed: float) -> void:
	for point: Vector3 in _lane(label)["spine"]:
		if point.z < ride.at.z and point.z > z:
			ride.go(_on(label, point.z), speed, {"station": label})
	ride.go(_on(label, z), speed, {"station": label})


## In free fall for `count` ticks. Returns the velocity left.
func _fly(ride: Maker, label: String, count: int, velocity: Vector3) -> Vector3:
	for i in count:
		velocity.y -= GRAVITY_STEP
		ride.at += velocity * TICK
		ride.stay(TICK, velocity, {"station": label})
	return velocity


## In one arc to `to`, going forward at `speed`.
func _fly_to(ride: Maker, label: String, to: Vector3, speed: float) -> Vector3:
	var count := roundi((ride.at.z - to.z) / speed / TICK)
	var way := (to - ride.at) / (count * TICK)
	return _fly(ride, label, count, way + Vector3.UP * GRAVITY_STEP * (count + 1) / 2.0)


func _drop(ride: Maker, label: String, velocity := Vector3(0, 0, -20)) -> void:
	while ride.at.y > _lab.place.fall_y - 0.1:
		velocity = _fly(ride, label, 1, velocity)


## A whole run over the last lip and down to the kill plane.
func _finish(ride: Maker, label: String, speed_in: float, speed_out: float) -> void:
	_down(ride, label)
	_go(ride, label, _first_join(label), speed_in)
	_go(ride, label, _end(label), speed_out)
	_drop(ride, label)


## A run that leaves the face `metres` past the first join.
func _fall(ride: Maker, label: String, speed_in: float, metres := 5.0) -> void:
	_down(ride, label)
	_go(ride, label, _first_join(label) - metres, speed_in)
	_drop(ride, label, Vector3(20, 0, -10))


func _tries(ride: Maker) -> Array[Dictionary]:
	return RideSurf.tries(ride.trail(), _lab)


func _hows(ride: Maker) -> Array:
	return _tries(ride).map(func(one: Dictionary) -> String: return one["how"])


func _lines(ride: Maker) -> Array[String]:
	return RideSurf.lines(ride.trail(), _lab)


## The fall to the kill plane after the last lip is how every finished run ends.
func test_over_the_last_lip_is_finished_with_its_speeds() -> void:
	for label: String in [SHARP, ROUND]:
		var ride := _ride(label)
		_finish(ride, label, 18.0, 27.0)
		var tries := _tries(ride)
		assert_eq(tries.size(), 1)
		assert_eq([tries[0]["lane"]["label"], tries[0]["how"]], [label, RideSurf.FINISHED])
		assert_almost_eq(float(tries[0]["in"]), 18.0, 0.01, "the whole speed, not only over the ground")
		assert_almost_eq(float(tries[0]["out"]), 27.0, 0.01)
		assert_eq(float(tries[0]["off"]), 0.0, "the fall after the last lip does not count")


func test_speed_in_is_taken_at_the_middle_of_a_rounded_join() -> void:
	var ride := _ride(ROUND)
	var join: Dictionary = _lane(ROUND)["joins"][0]
	_go(ride, ROUND, _first_join(ROUND) + 1.0, 15.0)
	_go(ride, ROUND, _first_join(ROUND) - 1.0, 18.0)
	_go(ride, ROUND, join["to"] - 1.0, 21.0)
	assert_almost_eq(float(_tries(ride)[0]["in"]), 18.0, 0.01)


func test_off_the_face_after_the_first_join_is_a_fall() -> void:
	var ride := _ride(SHARP)
	_fall(ride, SHARP, 18.0)
	assert_eq(_hows(ride), [RideLab.FELL])
	assert_almost_eq(float(_tries(ride)[0]["in"]), 18.0, 0.01)


## They fly on past the end, but beside the lane or under it.
func test_past_the_end_beside_or_under_the_lane_is_a_fall() -> void:
	for wide: bool in [true, false]:
		var ride := _ride(SHARP)
		_go(ride, SHARP, _end(SHARP) + 4.0, 20.0)
		ride.go(ride.at + (Vector3(6, 0, -4.5) if wide else Vector3(0, -4, -5)), 20.0, {"station": SHARP})
		_drop(ride, SHARP)
		assert_eq(_hows(ride), [RideLab.FELL], "wide" if wide else "under")


## Off the last ramp a little early still counts: they rode it.
func test_flying_over_the_end_is_finished() -> void:
	var ride := _ride(SHARP)
	_go(ride, SHARP, _end(SHARP) + 4.0, 20.0)
	ride.go(ride.at + Vector3(0, 1, -5), 20.0, {"station": SHARP})
	_drop(ride, SHARP)
	assert_eq(_hows(ride), [RideSurf.FINISHED])


## Thrown off the first join and over the other ramps: they pass the last lip without riding there.
func test_flown_over_the_other_ramps_is_not_finished() -> void:
	for label: String in [SHARP, ROUND]:
		var ride := _ride(label)
		_go(ride, label, _first_join(label) - 5.0, 18.0)
		_fly_to(ride, label, _on(label, _end(label)) + Vector3(0, 1, -1), 25.0)
		_drop(ride, label)
		var tries := _tries(ride)
		assert_eq(_hows(ride), [RideSurf.FLOWN], label)
		assert_eq([tries[0]["ramp"], tries[0]["over"]], [2, 2], label)


## The capsule leaves a join a little past it: that touch is the join's, not the next ramp's.
func test_the_last_join_alone_is_not_the_last_ramp() -> void:
	var last: Dictionary = _lane(SHARP)["joins"][-1]
	for past: Array in [[0.5, RideSurf.FLOWN], [2.0, RideSurf.FINISHED]]:
		var ride := _ride(SHARP)
		_go(ride, SHARP, last["to"] - past[0], 18.0)
		_fly_to(ride, SHARP, _on(SHARP, _end(SHARP)) + Vector3(0, 1, -1), 25.0)
		_drop(ride, SHARP)
		assert_eq(_hows(ride), [past[1]], "%.1f m past it" % past[0])


## Coming down in a bend is not riding the ramp before it.
func test_a_landing_in_a_bend_is_on_neither_ramp() -> void:
	var ride := _ride(ROUND)
	var joins: Array = _lane(ROUND)["joins"]
	_go(ride, ROUND, joins[0]["to"] + 1.0, 18.0)
	_fly_to(ride, ROUND, _on(ROUND, joins[1]["to"] + 1.0), 20.0)
	_go(ride, ROUND, _end(ROUND), 24.0)
	assert_eq([_hows(ride), int(_tries(ride)[0]["over"])], [[RideSurf.FINISHED], 1])


func test_a_graze_of_the_last_lip_is_not_the_last_ramp() -> void:
	var ride := _ride(SHARP)
	_go(ride, SHARP, _first_join(SHARP) - 5.0, 18.0)
	_fly_to(ride, SHARP, _on(SHARP, _end(SHARP)) + Vector3(0, 0, -0.2), 25.0)
	_drop(ride, SHARP, Vector3(0, 0, -25))
	assert_eq(_hows(ride), [RideSurf.FLOWN])


func test_a_ramp_flown_over_on_the_way_is_counted() -> void:
	var ride := _ride(SHARP)
	var joins: Array = _lane(SHARP)["joins"]
	_go(ride, SHARP, joins[0]["to"] - 0.5, 18.0)
	_fly_to(ride, SHARP, _on(SHARP, joins[1]["to"] - 5.0), 20.0)
	_go(ride, SHARP, _end(SHARP), 24.0)
	_drop(ride, SHARP)
	assert_eq(_hows(ride), [RideSurf.FINISHED])
	assert_eq(int(_tries(ride)[0]["over"]), 1)
	assert_string_contains(_lines(ride)[1], "off the ramp, 1 of 3 later ramps flown over")


func test_runs_that_flew_or_fell_say_where() -> void:
	var ride := _ride(SHARP)
	_go(ride, SHARP, _first_join(SHARP) - 5.0, 18.0)
	_fly_to(ride, SHARP, _on(SHARP, _end(SHARP)) + Vector3(0, 1, -1), 25.0)
	_drop(ride, SHARP)
	_fall(ride, SHARP, 21.0, _first_join(SHARP) - _lane(SHARP)["joins"][1]["to"] + 5.0)
	_fall(ride, SHARP, 21.0)
	assert_eq(_lines(ride)[1], "One kind only: A-5° 0 of 3 finished, 1 flew over the last ramp,"
		+ " 2 fell (off ramps 2, 3 of 4), 20.0 m/s in, 2 of 3 later ramps flown over.")


## Down beside the lane they bump the end of a later ramp: they came off the second.
func test_a_bump_under_the_faces_is_no_ride() -> void:
	var ride := _ride(SHARP)
	_go(ride, SHARP, _first_join(SHARP) - 5.0, 18.0)
	_fly(ride, SHARP, 100, Vector3(0, ride.table().numbers("vy")[-1] - 5.0, -30))
	ride.stay(TICK * 5, Vector3(0, -1, 0), {"station": SHARP})
	_drop(ride, SHARP)
	assert_eq([_hows(ride), int(_tries(ride)[0]["ramp"])], [[RideLab.FELL], 2])


## Off the lead-in ramp already: they only pass the join in the air.
func test_left_the_ramp_before_the_first_join_is_short_of_it() -> void:
	var ride := _ride(SHARP)
	_go(ride, SHARP, _first_join(SHARP) + 6.0, 18.0)
	var way := _fly_to(ride, SHARP, _on(SHARP, _first_join(SHARP) - 6.0) + Vector3(0, 1, 0), 20.0)
	_drop(ride, SHARP, way + Vector3(20, 0, 0))
	assert_eq(_hows(ride), [RideSurf.SHORT])


## Off the side in the first half of the bend: the join was reached.
func test_off_a_rounded_join_s_first_half_is_past_it() -> void:
	var ride := _ride(ROUND)
	var join: Dictionary = _lane(ROUND)["joins"][0]
	_go(ride, ROUND, join["from"] - 1.5, 18.0)
	var falling := ride.table().numbers("vy")
	_drop(ride, ROUND, Vector3(200, falling[-1], -10))
	assert_eq(_hows(ride), [RideLab.FELL])
	assert_almost_eq(float(_tries(ride)[0]["in"]), 18.0, 0.01)


## The restart comes before the kill plane, but they were off the ramp already.
func test_a_restart_on_the_way_down_is_still_a_fall() -> void:
	var ride := _ride(SHARP)
	_go(ride, SHARP, _first_join(SHARP) - 5.0, 18.0)
	_fly(ride, SHARP, 50, Vector3(20, 0, -10))
	_down(ride, SHARP)
	_go(ride, SHARP, -5.0, 11.0)
	assert_eq(_hows(ride), [RideLab.FELL])


func test_a_run_stopped_on_the_ramp_is_neither() -> void:
	var ride := _ride(SHARP)
	_go(ride, SHARP, _first_join(SHARP) - 5.0, 18.0)
	assert_eq(_hows(ride), [RideSurf.BROKEN_OFF])
	var lines := _lines(ride)
	assert_eq(lines[1], "One kind only: A-5° 1 broken off.")
	assert_false("falling speed" in "\n".join(lines), "no speed was given")


## Falling past the first join's place, far under it, is not reaching it.
func test_a_fall_before_the_first_join_is_kept_apart() -> void:
	var ride := _ride(SHARP)
	_go(ride, SHARP, _first_join(SHARP) + 10.0, 18.0)
	_drop(ride, SHARP, Vector3(16, 0, -18))
	assert_lt(ride.at.z, _first_join(SHARP))
	assert_eq(_hows(ride), [RideSurf.SHORT])
	assert_eq(_lines(ride), [
		"The joins: no run reached one.", "1 run fell before the first join.",
	] as Array[String])


## N pressed on the way to another lane leaves a run of a few ticks behind: nobody rode it.
func test_a_lane_left_before_the_first_join_is_no_run() -> void:
	var ride := _ride(SHARP)
	_go(ride, SHARP, -4.0, 11.0)
	_down(ride, "A-10°")
	_go(ride, "A-10°", -4.0, 11.0)
	_down(ride, ROUND)
	_finish(ride, ROUND, 18.0, 27.0)
	assert_eq(_hows(ride), [RideSurf.FINISHED])


func test_the_ramps_without_joins_have_no_part_in_it() -> void:
	for label: String in ["RAMP", "RAMP-L", "XFER", "CHAIN"]:
		var ride := Maker.new(_lab.place, _lab.stations[label])
		_drop(ride, label)
		assert_eq(_lines(ride), ["The joins: no run reached one."] as Array[String], label)


## Free fall between the first join and the last lip counts, before and after it does not.
func test_time_off_the_ramp_is_the_free_fall_between_the_joins() -> void:
	for label: String in [SHARP, ROUND]:
		var ride := _ride(label)
		var joins: Array = _lane(label)["joins"]
		for z: float in [joins[0]["from"] + 8.0, joins[0]["to"] - 2.0]:
			_go(ride, label, z, 18.0)
			var way := (_on(label, z - 1.0) - _on(label, z)).normalized() * 18.0
			_fly(ride, label, 12, way)
		_go(ride, label, _end(label), 18.0)
		_drop(ride, label)
		var tries := _tries(ride)
		assert_eq(_hows(ride), [RideSurf.FINISHED], label)
		assert_almost_eq(float(tries[0]["off"]), 0.1, 0.0001, label)


## On a face the fall is slowed to about 0.18 m/s a tick: never off, however long it lasts.
func test_sliding_down_the_face_is_on_the_ramp() -> void:
	var ride := _ride(SHARP)
	_go(ride, SHARP, _first_join(SHARP) - 1.0, 18.0)
	var way := (_on(SHARP, -51.0) - _on(SHARP, -50.0)).normalized() * 18.0
	for i in 60:
		way.y -= 0.181
		ride.at = _on(SHARP, ride.at.z - 0.15)
		ride.stay(TICK, way, {"station": SHARP})
	_go(ride, SHARP, _end(SHARP), 18.0)
	assert_eq(float(_tries(ride)[0]["off"]), 0.0)


func test_a_pair_is_compared_and_a_lane_alone_is_not() -> void:
	var ride := _ride(SHARP)
	_finish(ride, SHARP, 18.0, 24.0)
	_fall(ride, SHARP, 18.0)
	_finish(ride, ROUND, 18.0, 27.0)
	_finish(ride, ROUND, 19.0, 27.0)
	_fall(ride, "B-10°", 26.0)
	_finish(ride, "A-10°", 17.0, 17.0)
	assert_eq(_lines(ride), [
		"The joins: 1 lane pair compared, sharp against rounded. Rounded finished more often on 1, sharp on 0.",
		"Where both finished (1 pair), rounded gained 2.5 m/s more and was off the ramp as long.",
		"A-5° 1 of 2 finished, 1 fell (off ramp 2 of 4), 18.0 m/s in, 24.0 out, 0.00 s off the ramp;"
		+ " AR-5° 2 of 2 finished, 18.5 m/s in, 27.0 out, 0.00 s off the ramp.",
		"One kind only: A-10° 1 of 1 finished, 17.0 m/s in, 17.0 out, 0.00 s off the ramp;"
		+ " B-10° 0 of 1 finished, 1 fell (off ramp 2 of 4), 26.0 m/s in.",
		"Speeds here include the falling speed, so they read higher than the lab's own display.",
		"Why does not show: steering off the face and being thrown off by a join look the same.",
	] as Array[String])


## Each pair weighs the same, however many runs it had: +1 on one and +5 on the other is +3.
func test_pairs_weigh_the_same_and_a_run_broken_off_is_no_failure() -> void:
	var ride := _ride(SHARP)
	_finish(ride, SHARP, 18.0, 20.0)
	for i in 3:
		_finish(ride, ROUND, 18.0, 21.0)
	_go_and_stop(ride, ROUND)
	_finish(ride, "B-10°", 20.0, 25.0)
	_finish(ride, "BR-10°", 20.0, 30.0)
	_fall(ride, "BR-10°", 20.0)
	_fall(ride, "A-10°", 20.0)
	_fall(ride, "AR-10°", 20.0)
	var lines := _lines(ride)
	assert_eq(lines.slice(0, 2), [
		"The joins: 3 lane pairs compared, sharp against rounded. Rounded finished more often on 0,"
		+ " sharp on 1, both the same on 2.",
		"Where both finished (2 pairs), rounded gained 3.0 m/s more and was off the ramp as long.",
	] as Array[String])
	assert_string_contains(lines[2], "AR-5° 3 of 3 finished, 1 broken off, 18.0 m/s in, 21.0 out")


func test_less_speed_and_less_time_off_are_said_as_less() -> void:
	var ride := _ride(SHARP)
	_go(ride, SHARP, _first_join(SHARP) - 1.0, 18.0)
	_fly(ride, SHARP, 12, (_on(SHARP, -51.0) - _on(SHARP, -50.0)).normalized() * 18.0)
	_go(ride, SHARP, _end(SHARP), 28.0)
	_drop(ride, SHARP)
	_finish(ride, ROUND, 18.0, 26.0)
	assert_eq(_lines(ride)[1],
		"Where both finished (1 pair), rounded gained 2.0 m/s less and was off the ramp 0.10 s less.")


func test_two_that_never_finish_have_no_speeds_to_compare() -> void:
	var ride := _ride(SHARP)
	_fall(ride, SHARP, 18.0)
	_fall(ride, ROUND, 18.0)
	var lines := _lines(ride)
	assert_eq(lines[0], "The joins: 1 lane pair compared, sharp against rounded, finished as often either way.")
	assert_eq(lines[1], "A-5° 0 of 1 finished, 1 fell (off ramp 2 of 4), 18.0 m/s in;"
		+ " AR-5° 0 of 1 finished, 1 fell (off ramp 2 of 4), 18.0 m/s in.")


func test_a_pair_broken_off_on_a_side_was_ridden_both_ways() -> void:
	var ride := _ride(SHARP)
	_finish(ride, SHARP, 18.0, 24.0)
	_go_and_stop(ride, ROUND)
	_go_and_stop(ride, "A-10°")
	_go_and_stop(ride, "AR-10°")
	_fall(ride, "B-10°", 20.0)
	assert_eq(_lines(ride).slice(0, 3), [
		"The joins: none to compare yet.",
		"Both kinds ridden, but one or both always broken off: A-5° 1 of 1 finished, 18.0 m/s in,"
		+ " 24.0 out, 0.00 s off the ramp; AR-5° 1 broken off. A-10° 1 broken off; AR-10° 1 broken off.",
		"One kind only: B-10° 0 of 1 finished, 1 fell (off ramp 2 of 4), 20.0 m/s in.",
	] as Array[String])


func test_a_pair_broken_off_on_a_side_stands_beside_the_compared_ones() -> void:
	var ride := _ride(SHARP)
	_fall(ride, SHARP, 18.0)
	_fall(ride, ROUND, 18.0)
	_go_and_stop(ride, "A-10°")
	_go_and_stop(ride, "AR-10°")
	var lines := _lines(ride)
	assert_eq(lines[0], "The joins: 1 lane pair compared, sharp against rounded, finished as often either way.")
	assert_eq(lines[2], "Both kinds ridden, but one or both always broken off:"
		+ " A-10° 1 broken off; AR-10° 1 broken off.")


func test_the_report_answers_the_lab() -> void:
	var ride := _ride(SHARP)
	_finish(ride, SHARP, 18.0, 24.0)
	var lines := RideReport.lines("surf-lab_x.csv", ride.text(), null, LabSurvey.of)
	assert_eq(lines[1], "The joins: none to compare yet.")


## Set down, past the first join, and the recording goes on elsewhere.
func _go_and_stop(ride: Maker, label: String) -> void:
	_down(ride, label)
	_go(ride, label, _first_join(label) - 5.0, 18.0)

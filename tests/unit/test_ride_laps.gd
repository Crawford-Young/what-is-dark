extends GutTest
## Laps, falls and catches as the report says them (issue #26).

const Maker := preload("res://tests/fixtures/ride_maker.gd")


func _place() -> RidePlace:
	var place := RidePlace.new()
	place.door_progress = 390.0
	place.fall_y = -50.0
	place.fall_depth = 6.0
	place.line = CourseProgress.new(PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -400)]))
	return place


## 2 s of standing, a lap with a fall in it, one cut short with L, one caught and never finished.
func _ride() -> Maker:
	var ride: Maker = Maker.new(_place(), Vector3.ZERO)
	ride.stay(2.0, Vector3.ZERO, {"on_floor": 1}).go(Vector3(0, 0, -150), 50.0)
	ride.go(Vector3(0, -6.5, -150), 13.0).fall_to(Vector3(0, 1, -100)).stay(0.7)
	ride.go(Vector3(0, 0, -391), 50.0)
	ride.at = Vector3(0, 1, 0)
	ride.loop = 1
	ride.go(Vector3(0, 0, -80), 40.0)
	ride.at = Vector3(0, 1, 0)
	ride.loop = 2
	return ride.go(Vector3(0, 0, -120), 40.0).catch_to(Vector3(0, 1, 0)).go(Vector3(0, 0, -60), 30.0)


func test_a_lap_runs_from_the_first_move_to_the_door() -> void:
	var laps := RideLaps.laps(_ride().trail())
	assert_eq(laps.size(), 3)
	assert_eq(laps[0]["how"], RideTrail.DOOR)
	# 150 m and 291 m at 50 m/s, 6.5 m down at 13, the fall's 0.3 s and the rider's own 0.7 s; the
	# 2 s of standing before the first move are no part of it.
	assert_almost_eq(float(laps[0]["seconds"]), 3.0 + 0.5 + 0.3 + 0.7 + 5.82, 0.05)
	assert_eq(laps[0]["falls"], 1)
	assert_eq(laps[1]["how"], RideTrail.SKIP)
	assert_eq(laps[1]["loop"], 1)
	assert_almost_eq(float(laps[1]["reached"]), 80.0, 0.5)
	assert_eq(laps[2]["how"], RideLaps.UNFINISHED)
	assert_eq(laps[2]["catches"], 1)
	assert_almost_eq(float(laps[2]["reached"]), 120.0, 0.5)


func test_the_lines_say_the_answer_first() -> void:
	var lines := RideLaps.lines(_ride().trail())
	assert_eq(lines[0], "1 lap finished, best 10.3 s. 1 fall, 1 catch. Loops ridden: 0 to 2.")
	var words := "\n".join(lines)
	assert_string_contains(words, "Lap 1 (loop 0): 10.3 s, 1 fall, 0 catches.")
	assert_string_contains(words, "Lap 2 (loop 1): skipped with L at 80 m, 0 falls, 0 catches.")
	assert_string_contains(words, "Lap 3 (loop 2): not finished, got to 120 m of 390 m, 0 falls, 1 catch.")
	assert_string_contains(words, "Fall at 150 m (loop 0, 5.5 s into the ride): moving again after 1.0 s.")
	assert_string_contains(words, "Caught at 120 m (loop 2,")
	assert_string_contains(words, "After a fall, moving again in 1.0 s on average, 1.0 s at most.")


func test_an_unclear_jump_is_printed_with_its_reason() -> void:
	var ride: Maker = Maker.new(_place(), Vector3.ZERO)
	ride.go(Vector3(0, 0, -120), 40.0)
	ride.at = Vector3.ZERO
	var words := "\n".join(RideLaps.lines(ride.stay(0.2).trail()))
	assert_string_contains(words, "Unclear at 120 m")
	assert_string_contains(words, "moved 120 m in one tick")


func test_a_rider_who_never_moves_has_no_lap_time() -> void:
	var ride: Maker = Maker.new(_place(), Vector3.ZERO)
	var lines := RideLaps.lines(ride.stay(1.0).trail())
	assert_string_contains(lines[0], "No lap finished. 0 falls, 0 catches.")
	assert_string_contains(lines[1], "got to 0 m")


## The door's flash is the course's time, not the rider's: a lap ends where they pass the door.
func test_a_lap_s_time_leaves_the_flash_out() -> void:
	var ride: Maker = Maker.new(_place(), Vector3.ZERO).go(Vector3(0, 0, -390.01), 50.0)
	ride.stay(0.15, Vector3(0, 0, -50))
	ride.at = Vector3(0, 1, 0)
	ride.loop = 1
	var laps := RideLaps.laps(ride.stay(0.1).trail())
	assert_eq(laps[0]["how"], RideTrail.DOOR)
	assert_almost_eq(float(laps[0]["seconds"]), 390.0 / 50.0, 0.02)


func test_l_tapped_after_the_door_is_no_lap() -> void:
	var ride: Maker = Maker.new(_place(), Vector3.ZERO).go(Vector3(0, 0, -390.01), 50.0).stay(0.15)
	for loop: int in [1, 2]:
		ride.at = Vector3(0, 1, 0)
		ride.loop = loop
		ride.stay(0.2, Vector3(0, 0, -5))
	var lines := RideLaps.lines(ride.trail())
	assert_string_starts_with(lines[0], "1 lap finished, best 7.8 s.")
	assert_string_contains(lines[2], "Lap 2 (loop 1): skipped with L at 0 m")


## The rows that would tell a door from L are gone, but the lap did end.
func test_a_loop_that_rose_in_a_hole_ends_its_lap_unclear() -> void:
	var ride: Maker = Maker.new(_place(), Vector3.ZERO).go(Vector3(0, 0, -380), 50.0)
	ride.tick += 60
	ride.at = Vector3(0, 1, 0)
	ride.loop = 1
	var lines := RideLaps.lines(ride.go(Vector3(0, 0, -50), 50.0).trail())
	assert_string_starts_with(lines[0], "No lap finished.")
	assert_string_contains(lines[0], "Loops ridden: 0 to 1.")
	assert_string_starts_with(lines[1], "Lap 1 (loop 0): unclear how it ended, got to 380 m of 390 m,")
	assert_string_starts_with(lines[2], "Lap 2 (loop 1): not finished, got to 50 m")


func test_a_recording_that_stops_in_a_fall_has_an_unfinished_lap() -> void:
	var ride: Maker = Maker.new(_place(), Vector3.ZERO).go(Vector3(0, 0, -150), 50.0)
	ride.go(Vector3(0, -6.5, -150), 13.0).stay(0.05, Vector3(0, -13, 0), {"held": 1})
	var laps := RideLaps.laps(ride.trail())
	assert_eq(laps.map(func(l: Dictionary) -> Array: return [l["how"], l["falls"]]), [
		[RideLaps.UNFINISHED, 1]
	])


## Stopped within the door's flash, before the loop's jump: the lap was ridden to its end.
func test_a_recording_that_stops_in_the_door_s_flash_has_a_finished_lap() -> void:
	var ride: Maker = Maker.new(_place(), Vector3.ZERO).go(Vector3(0, 0, -395), 20.0)
	var lap := RideLaps.laps(ride.trail())[-1]
	assert_eq(lap["how"], RideTrail.DOOR)
	assert_almost_eq(float(lap["seconds"]), 390.0 / 20.0, 0.02)

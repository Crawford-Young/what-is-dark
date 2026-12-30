extends GutTest
## What a recording of the first course with blocks says about each spacing (#17), on made-up
## rides. `test_ride_blocks_live.gd` rides the real course. z here is PROGRESS negated: the line
## runs down -z.

const Maker := preload("res://tests/fixtures/ride_maker.gd")
const TICK := 1.0 / 120.0
const NEAR_LIP := 614.0
## [edge gap m, block count, block depth m, far lip m] - stated by hand, as `test_slice_blocks.gd`.
const SPACINGS := {
	"BLOCKS-3": [3.0, 4, 5.0, 649.0],
	"BLOCKS-5": [5.0, 3, 4.5, 647.5],
	"BLOCKS-6": [6.0, 2, 6.837, 645.674],
}

var _ride: Maker
var _station := "BLOCKS-6"


func before_each() -> void:
	_ride = Maker.new(RidePlace.for_ride("first-course-blocks"), Vector3.ZERO)
	_station = "BLOCKS-6"


func _cells(on_floor: int) -> Dictionary:
	return {"station": _station, "on_floor": on_floor}


## Stands the made rider at `progress`, as the start of a ride or after a teleport.
func _at(progress: float) -> void:
	_ride.at = Vector3(0, 0, -progress)
	_ride.stay(TICK, Vector3.ZERO, _cells(1))


func _run(progress: float, speed := 15.0) -> void:
	_ride.at.y = 0.0
	_ride.go(Vector3(_ride.at.x, 0, -progress), speed, _cells(1))


## Through the air to `progress` at height 0, up first if `jumped`.
func _fly(progress: float, speed := 15.0, jumped := true) -> void:
	var from := _ride.at
	var to := Vector3(0, 0, -progress)
	var count := maxi(roundi(absf(to.z - from.z) / speed / TICK), 2)
	for i in count:
		var done := float(i + 1) / count
		_ride.at = from.lerp(to, done)
		_ride.at.y = 6.0 * done * (1.0 - done) if jumped else 0.0
		var forward := -speed * signf(from.z - to.z)
		_ride.stay(TICK, Vector3(0, 3.0 if jumped and done < 0.5 else -3.0, forward), _cells(0))


## A jump that comes down at `progress` and stays `ticks` rows on the floor.
func _hop(progress: float, speed := 15.0, ticks := 1) -> void:
	_fly(progress, speed)
	_ride.stay(ticks * TICK, Vector3.ZERO, _cells(1))


## Down and past the fall plane.
func _drop(progress: float) -> void:
	_ride.go(Vector3(0, -6.2, -progress), 15.0, _cells(0))


## The fall reset, back to marker 600.
func _fallen_to_the_marker() -> void:
	_ride.fall_to(Vector3(0, 1, -600))
	_ride.at.y = 0.0


func _middle(spacing: String, block: int) -> float:
	var s: Array = SPACINGS[spacing]
	return NEAR_LIP + s[0] * block + s[2] * (block - 1) + s[2] / 2.0


## Onto the near floor, off the lip, block by block, and on along the far floor.
func _cross(spacing: String, speed := 15.0, ticks := 1) -> void:
	_station = spacing
	_at(590.0)
	_run(NEAR_LIP - 0.5, speed)
	for block in range(1, SPACINGS[spacing][1] + 1):
		_hop(_middle(spacing, block), speed, ticks)
	_hop(SPACINGS[spacing][3] + 2.0, speed)
	_run(SPACINGS[spacing][3] + 8.0, speed)


func _tries() -> Array[Dictionary]:
	return RideBlocks.tries(_ride.table())["tries"]


func _lines() -> String:
	return "\n".join(RideBlocks.lines(_ride.trail()))


func _hows() -> Array:
	return _tries().map(func(one: Dictionary) -> String: return one["how"])


func _ats(one: Dictionary) -> Array:
	return (one["stops"] as Array).map(func(stop: Dictionary) -> int: return stop["at"])


func test_a_crossing_of_each_spacing_block_by_block() -> void:
	for spacing: String in SPACINGS:
		before_each()
		_cross(spacing, 14.0)
		var all := _tries()
		assert_eq(all.size(), 1, spacing)
		assert_eq(all[0]["spacing"], spacing)
		assert_eq(all[0]["how"], RideGate.CROSSED, spacing)
		assert_eq(_ats(all[0]), range(SPACINGS[spacing][1] + 2), spacing)
		assert_almost_eq(float(all[0]["stops"][0]["off"]), 14.0, 0.01, spacing)


func test_it_says_which_jumps_were_hops_and_which_took_steps() -> void:
	_station = "BLOCKS-5"
	_at(590.0)
	_run(NEAR_LIP - 0.5)
	_hop(_middle("BLOCKS-5", 1), 15.0, 1)
	_hop(_middle("BLOCKS-5", 2), 15.0, 2)
	_hop(_middle("BLOCKS-5", 3), 15.0, 61)
	_hop(650.0)
	_run(655.0)
	var text := _lines()
	assert_string_contains(text, "block 1 (hopped on, off at 15.0)")
	assert_string_contains(text, "block 2 (hopped on, off at 15.0)")
	assert_string_contains(text, "block 3 (0.5 s with steps, off at 15.0)")
	assert_string_contains(text, "Off the blocks: 2 hopped, 1 after steps.")


func test_a_miss_says_how_far_short() -> void:
	_at(590.0)
	_run(NEAR_LIP - 0.5)
	_fly(618.0)
	_drop(619.0)
	_fallen_to_the_marker()
	_run(605.0)
	var all := _tries()
	assert_eq(_hows(), [RideLab.FELL])
	assert_eq(_ats(all[0]), [0])
	var text := _lines()
	assert_string_contains(text, "2.0 m short of block 1")
	assert_string_contains(text, "can't tell whether the target was clicked")
	assert_string_contains(text, "BLOCKS-6 crossed 0 of 1 try")


func test_a_fall_on_loop_5_is_a_try_like_any_other() -> void:
	_ride.loop = 5
	_at(590.0)
	_run(620.0)
	_drop(622.0)
	_fallen_to_the_marker()
	assert_eq(_hows(), [RideLab.FELL])
	assert_eq(_tries()[0]["loop"], 5)


func test_a_catch_over_the_void() -> void:
	_at(590.0)
	_run(NEAR_LIP - 0.5)
	_hop(_middle("BLOCKS-6", 1))
	_fly(626.0)
	_ride.catch_to(Vector3(0, 1, -520))
	assert_eq(_hows(), [RideLab.CAUGHT])
	assert_eq(_ats(_tries()[0]), [0, 1])


func test_a_catch_on_the_near_floor_is_no_try() -> void:
	_at(590.0)
	_run(605.0)
	_ride.catch_to(Vector3(0, 1, -520))
	assert_eq(_tries(), [] as Array[Dictionary])


func test_a_ride_that_ends_in_the_air_is_unfinished() -> void:
	_at(590.0)
	_run(NEAR_LIP - 0.5)
	_hop(_middle("BLOCKS-6", 1))
	_fly(627.0)
	assert_eq(_hows(), [RideLab.UNFINISHED])


func test_missing_rows_over_the_void_make_the_try_unclear() -> void:
	_at(590.0)
	_run(NEAR_LIP - 0.5)
	_fly(620.0)
	_ride.tick += 60
	_fly(630.0)
	assert_eq(_hows(), [RideLab.UNCLEAR])


func test_missing_rows_across_the_lip_are_a_try_that_is_unclear() -> void:
	_at(590.0)
	_run(612.0)
	_ride.tick += 60
	_ride.at = Vector3(0, 1.0, -622.0)
	_ride.stay(TICK, Vector3(0, 0, -15), _cells(0))
	_fly(626.0)
	assert_eq(_hows(), [RideLab.UNCLEAR])


func test_the_next_loop_over_the_void_ends_the_try_as_started_over() -> void:
	_at(590.0)
	_run(NEAR_LIP - 0.5)
	_fly(620.0)
	_ride.loop = 1
	_ride.at = Vector3(0, 1, 0)
	_ride.stay(0.1, Vector3.ZERO, _cells(0))
	assert_eq(_hows(), [RideLab.AGAIN])


func test_the_next_loop_on_the_way_down_is_a_fall() -> void:
	_at(590.0)
	_run(620.0)
	_ride.go(Vector3(0, -3.0, -622), 15.0, _cells(0))
	_ride.loop = 1
	_ride.at = Vector3(0, 1, 0)
	_ride.stay(0.1, Vector3.ZERO, _cells(0))
	assert_eq(_hows(), [RideLab.FELL])


func test_a_jump_back_onto_the_near_floor_after_a_block() -> void:
	_at(590.0)
	_run(NEAR_LIP - 0.5)
	_hop(_middle("BLOCKS-6", 1), 15.0, 30)
	_hop(610.0, 10.0, 30)
	_run(600.0)
	assert_eq(_hows(), [RideBlocks.BACK])
	assert_eq(_ats(_tries()[0]), [0, 1, 0])
	assert_string_contains(_lines(), "back on the near floor")


func test_a_look_over_the_edge_is_no_try() -> void:
	_at(590.0)
	_run(614.3)
	_run(610.0)
	_fly(617.0)
	_fly(611.0)
	_ride.stay(TICK, Vector3.ZERO, _cells(1))
	_run(600.0)
	assert_eq(_tries(), [] as Array[Dictionary])
	assert_string_contains(_lines(), "No try at the stepping blocks")


func test_a_fall_elsewhere_on_the_course_is_no_try() -> void:
	_at(890.0)
	_run(900.0)
	_drop(903.0)
	_ride.fall_to(Vector3(0, 1, -830))
	assert_eq(_tries(), [] as Array[Dictionary])


func test_a_fall_off_the_near_floors_side_is_no_try() -> void:
	_at(590.0)
	_ride.go(Vector3(5.9, 0, -606), 15.0, _cells(1))
	_ride.go(Vector3(7.0, -0.5, -611), 15.0, _cells(0))
	_ride.go(Vector3(8.5, -6.2, -617), 17.0, _cells(0))
	_fallen_to_the_marker()
	assert_eq(_tries().size(), 0, "they went down before the lip, not over it")


func test_a_rider_who_starts_past_the_void_makes_no_try() -> void:
	_at(660.0)
	_run(646.0)
	_fly(635.0)
	_drop(634.0)
	_ride.fall_to(Vector3(0, 1, -650))
	_run(700.0)
	assert_eq(_tries(), [] as Array[Dictionary])


## From the wall ride over the lip, with nothing stood on since the lap's start.
func test_a_rider_who_comes_in_through_the_air_still_makes_a_try() -> void:
	_ride.at = Vector3(0, 0, -605)
	_ride.stay(TICK, Vector3(0, 0, -16), _cells(0))
	_ride.go(Vector3(0, 0, -615), 16.0, _cells(0))
	_fly(_middle("BLOCKS-6", 1), 16.0, false)
	_ride.stay(TICK, Vector3.ZERO, _cells(1))
	_hop(_middle("BLOCKS-6", 2))
	_hop(648.0)
	assert_eq(_hows(), [RideGate.CROSSED])
	assert_almost_eq(float(_tries()[0]["stops"][0]["off"]), 16.0, 0.01)


func test_a_spacing_switched_between_tries_splits_them() -> void:
	_cross("BLOCKS-3")
	_ride.loop = 1
	_cross("BLOCKS-5", 16.0)
	_ride.loop = 2
	_station = "BLOCKS-5"
	_at(590.0)
	_run(620.0, 12.0)
	_drop(621.0)
	_fallen_to_the_marker()
	var all := _tries()
	assert_eq(all.map(func(one: Dictionary) -> String: return one["spacing"]),
		["BLOCKS-3", "BLOCKS-5", "BLOCKS-5"])
	var lines := RideBlocks.lines(_ride.trail())
	assert_eq(lines[0],
		"Stepping blocks: BLOCKS-3 crossed 1 of 1 try, median 15.0 m/s at take-off; BLOCKS-5 crossed "
		+ "1 of 2 tries, median 14.0 m/s at take-off; BLOCKS-6 not tried.")


func test_a_spacing_changed_under_the_rider_ends_the_try_as_unclear() -> void:
	_at(590.0)
	_run(NEAR_LIP - 0.5)
	_fly(620.0)
	_station = "BLOCKS-3"
	_fly(630.0)
	assert_eq(_hows(), [RideLab.UNCLEAR])
	assert_eq(_tries()[0]["spacing"], "BLOCKS-6")


## A long last jump can pass 650, where a waiting pick is applied, before the rider lands.
func test_a_spacing_changed_past_the_far_lip_leaves_the_crossing() -> void:
	_at(590.0)
	_run(NEAR_LIP - 0.5)
	_hop(_middle("BLOCKS-6", 1))
	_hop(_middle("BLOCKS-6", 2))
	_fly(649.0)
	_station = "BLOCKS-3"
	_fly(655.0)
	assert_eq(_hows(), [RideGate.CROSSED])


func test_rows_that_name_no_spacing_are_said_and_counted_in_none() -> void:
	for station in ["", "BLOCKS-9"]:
		before_each()
		_station = station
		_at(590.0)
		_run(620.0)
		_drop(622.0)
		_fallen_to_the_marker()
		assert_eq(_tries(), [] as Array[Dictionary])
		var text := _lines()
		assert_string_contains(text, "went over the lip once on rows that name no spacing")
		assert_string_contains(text, "station \"%s\"" % station)
		assert_string_contains(text, "1 fall")


func test_a_recording_without_the_station_column_gets_a_plain_sentence() -> void:
	_ride.columns.erase("station")
	_at(590.0)
	_run(605.0)
	var lines := RideBlocks.lines(_ride.trail())
	assert_string_contains(lines[0], "does not say which spacing stood")
	assert_string_contains(lines[1], "No lap finished")


func test_the_report_gives_the_spacings_and_then_the_laps() -> void:
	_cross("BLOCKS-6")
	var said := RideReport.lines("first-course-blocks_x.csv", _ride.text(), null)
	assert_string_starts_with(said[0], "The first course, with blocks, ")
	assert_string_starts_with(said[1], "Stepping blocks: ")
	assert_string_contains("\n".join(said), "Lap 1 (loop 0): not finished")


func test_a_damaged_row_is_said() -> void:
	_cross("BLOCKS-6")
	var rows := _ride.text().split("\n")
	rows[40] = "1,2,3"
	var said := RideReport.lines("first-course-blocks_x.csv", "\n".join(rows), null)
	assert_has(said, "1 damaged row left out.")
	assert_string_contains("\n".join(said), "BLOCKS-6 crossed 1 of 1 try")

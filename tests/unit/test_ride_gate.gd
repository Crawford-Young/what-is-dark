extends GutTest
## What the gate lab's recording says of each try at a lane (issue #26), on made-up rides.
## `test_ride_pursuit_gate_live.gd` rides the real lab.

const Maker := preload("res://tests/fixtures/ride_maker.gd")
const TICK := 1.0 / 120.0

var _lab: RideLab
var _ride: Maker
var _lane := {}


func before_all() -> void:
	_lab = LabSurvey.of("gate-lab")


func before_each() -> void:
	_ride = Maker.new(_lab.place, Vector3.ZERO)


## At the start of a lane, in the air as the lab spawns the rider.
func _start(label: String) -> void:
	_lane = _lab.lanes.filter(func(lane: Dictionary) -> bool: return lane["label"] == label)[0]
	_ride.at = _lab.stations[label]
	_ride.stay(TICK, Vector3.ZERO, _cells(0))


func _cells(on_floor: int) -> Dictionary:
	return {"station": _lane["label"], "on_floor": on_floor}


func _walk(z: float, speed := 20.0) -> void:
	_ride.at.y = 0.0
	_ride.go(Vector3(_ride.at.x, 0, z), speed, _cells(1))


## Through the air to `z` at height 0, `aside` metres off the lane's middle, up first if `jumped`.
func _fly(z: float, speed: float, aside := 0.0, jumped := true) -> void:
	var from := _ride.at
	var to := Vector3(float(_lane["x"]) + aside, 0, z)
	var count := roundi(absf(z - from.z) / speed / TICK)
	for i in count:
		var done := float(i + 1) / count
		_ride.at = from.lerp(to, done)
		_ride.at.y = 6.0 * done * (1.0 - done) if jumped else 0.0
		_ride.stay(TICK, Vector3(0, 3.0 if jumped and done < 0.5 else -3.0, -speed), _cells(0))


func _hop(z: float, speed: float, stood := 0.0) -> void:
	_fly(z, speed)
	_ride.stay(TICK + stood, Vector3.ZERO, _cells(1))


func _drop() -> void:
	_ride.go(Vector3(_ride.at.x, _lab.place.fall_y - 0.1, _ride.at.z), 15.0, _cells(0))


func _middle(block: int) -> float:
	return (_lab.place.box_named(_lane["blocks"][block - 1])["center"] as Vector3).z


func _edge(block: int, side: float) -> float:
	var size: Vector3 = _lab.place.box_named(_lane["blocks"][block - 1])["size"]
	return _middle(block) + side * size.z / 2.0


func _tries() -> Array[Dictionary]:
	return RideGate.tries(_ride.trail(), _lab)


func _lines() -> String:
	return "\n".join(RideGate.lines(_ride.trail(), _lab))


func _cross_five() -> void:
	_start("BLOCKS-5")
	_walk(_lane["lip"] + 0.5)
	_hop(_middle(1), 12.0, 0.5)
	_hop(_middle(2), 13.0)
	_hop(_middle(3), 14.0, 1.2)
	_hop(_lane["far"] - 1.0, 15.0)
	_walk(_lane["far"] - 20.0)


func test_a_crossing_block_by_block() -> void:
	_cross_five()
	var all := _tries()
	assert_eq(all.size(), 1)
	assert_eq(all[0]["how"], RideGate.CROSSED)
	var stops: Array = all[0]["stops"]
	assert_eq(stops.map(func(s: Dictionary) -> int: return s["at"]), [0, 1, 2, 3, 4])
	var speeds := [12.0, 13.0, 14.0, 15.0]
	for i in 4:
		assert_almost_eq(float(stops[i]["off"]), float(speeds[i]), 0.01)
		assert_true(stops[i]["jumped"])
	var stood := [0.5, 0.0, 1.2]
	for i in 3:
		assert_almost_eq(float(stops[i + 1]["stood"]), float(stood[i]), 0.02)
	var said := _lines()
	assert_string_starts_with(said, "4 of 4 jumps landed. A recording can't tell")
	assert_string_contains(said, "BLOCKS-5: 1 try, 1 crossed. 4 of 4 jumps landed.")
	assert_string_contains(said, "Try 1 crossed: off the lip at 12.0 m/s, block 1 (0.5 s, off at"
		+ " 13.0), block 2 (0.0 s, off at 14.0), block 3 (1.2 s, off at 15.0), the far floor.")
	assert_string_contains(said, "can't tell whether the far blocks were read in time")
	assert_false(said.contains("clicked"), "every block they needed was out")


func test_falls_short_past_and_beside_the_next_block() -> void:
	_start("BLOCKS-3")
	_walk(_lane["lip"] + 1.0)
	_hop(_middle(1), 12.0)
	_fly(_edge(2, 1.0) + 0.8, 9.0)
	_drop()
	_start("BLOCKS-3")
	_walk(_lane["lip"] + 1.0)
	_hop(_middle(1), 12.0)
	_fly(_edge(2, -1.0) - 1.5, 21.0)
	_drop()
	_start("BLOCKS-3")
	_walk(_lane["lip"] + 1.0)
	_hop(_middle(1), 12.0)
	_fly(_middle(2), 12.0, -2.2)
	_drop()
	assert_eq(_tries().map(func(t: Dictionary) -> String: return t["how"]),
		[RideLab.FELL, RideLab.FELL, RideLab.FELL])
	var said := _lines()
	assert_string_starts_with(said, "3 of 6 jumps landed")
	assert_string_contains(said, "BLOCKS-3: 3 tries, 0 crossed, 3 fell. 3 of 6 jumps landed.")
	assert_string_contains(said, "off at 9.0), then 0.8 m short of block 2.")
	assert_string_contains(said, "off at 21.0), then 1.5 m past block 2 and 1.5 m short of block 3.")
	assert_string_contains(said, "off at 12.0), then 0.7 m beside block 2.")
	assert_false(said.contains("clicked"), "each of them had landed on a block")


func test_a_fall_short_of_the_far_floor() -> void:
	_start("BLOCKS-3")
	_walk(_lane["lip"] + 1.0)
	for block in [1, 2, 3, 4]:
		_hop(_middle(block), 12.0)
	_fly(_lane["far"] + 0.6, 8.0)
	_drop()
	assert_string_contains(_lines(), "then 0.6 m short of the far floor.")


## The rider's capsule reaches past an edge, so they can stand on the floor just short of its box.
func test_the_far_floors_edge_is_crossed() -> void:
	_start("BLOCKS-5")
	_walk(_lane["lip"] + 0.5)
	_hop(_middle(3), 30.0)
	_hop(_lane["far"] + 0.2, 12.0)
	_drop()
	assert_eq(_tries()[0]["how"], RideGate.CROSSED)
	assert_string_starts_with(_lines(), "2 of 2 jumps landed, 1 of them over a block.")


func test_a_fall_through_a_block_that_was_not_out() -> void:
	_start("BLOCKS-6")
	_walk(_lane["lip"] + 1.0)
	_fly(_middle(1), 12.0)
	_drop()
	var said := _lines()
	assert_string_contains(said, "off the lip at 12.0 m/s, then through block 1, not out yet.")
	assert_string_contains(said, "clicked", "with no block landed on, the click is a guess")


func test_a_jump_over_a_block_and_a_step_off_the_edge() -> void:
	_start("BLOCKS-3")
	_walk(_lane["lip"] + 1.0)
	_hop(_middle(2), 20.0)
	_fly(_edge(2, -1.0) - 1.0, 5.0, 0.0, false)
	_drop()
	var stops: Array = _tries()[0]["stops"]
	assert_eq(stops.map(func(s: Dictionary) -> int: return s["at"]), [0, 2])
	assert_false(stops[1]["jumped"])
	var said := _lines()
	assert_string_starts_with(said, "1 of 1 jump landed, 1 of them over a block.", "a step off is no jump")
	assert_string_contains(said, "over block 1 to block 2 (0.0 s, stepped off at 5.0), then 2.0 m short of block 3.")


func test_hops_on_one_block_are_one_stop() -> void:
	_start("BLOCKS-5")
	_walk(_lane["lip"] + 0.5)
	_hop(_middle(1) + 1.0, 12.0)
	_hop(_middle(1), 2.0)
	_hop(_middle(2), 13.0)
	var stops: Array = _tries()[0]["stops"]
	assert_eq(stops.map(func(s: Dictionary) -> int: return s["at"]), [0, 1, 2])
	assert_almost_eq(float(stops[1]["stood"]), 0.5, 0.03, "first touch to last")
	assert_almost_eq(float(stops[1]["off"]), 13.0, 0.01)
	assert_string_contains(_lines(), "Try 1 unfinished: ")
	assert_string_contains(_lines(), "block 2 (0.0 s).", "the ride ends there")


func test_hops_on_the_way_to_the_lip_are_no_jump_at_the_blocks() -> void:
	_start("BLOCKS-5")
	_walk(-20.0)
	_hop(-40.0, 25.0)
	_hop(_lane["lip"] + 0.5, 25.0)
	_hop(_middle(1), 12.0)
	_drop()
	var said := _lines()
	assert_string_starts_with(said, "1 of 1 jump landed")
	assert_string_contains(said, "off the lip at 12.0 m/s, block 1")


func test_a_run_that_never_reached_the_line_is_no_try() -> void:
	_start("BLOCKS-3")
	_walk(-30.0)
	_start("RETRACT-15")
	_start("BLOCKS-5")
	_walk(-59.0)
	assert_eq(_tries().size(), 0)
	assert_string_starts_with(_lines(), "No try at the stepping blocks")


## They cross the line, look the void over and start again, hopping on the spot or not.
func test_standing_at_the_edge_is_no_try() -> void:
	for label: String in ["BLOCKS-5", "DEPLOY-30"]:
		_start(label)
		_walk(_lane["lip"] - 0.2, 5.0)
		_start(label)
		_walk(_lane["lip"] + 0.1)
		_hop(_lane["lip"] - 0.2, 1.0)
		_fly(_lane["lip"] - 0.3, 1.0)
		_start(label)
		_walk(_lane["lip"] + 1.0)
		_fly(_lane["lip"] - 1.0, 5.0)
		_fly(_lane["lip"] + 1.0, 5.0)
		_walk(_lane["lip"] + 1.5)
	assert_eq(_tries().size(), 0)
	assert_string_starts_with(_lines(), "No try at the stepping blocks")


func test_a_restart_over_the_void_is_a_try() -> void:
	for label: String in ["BLOCKS-5", "DEPLOY-30"]:
		_start(label)
		_walk(_lane["lip"] + 0.5)
		_fly(_lane["lip"] - 2.0, 12.0)
	_start("BLOCKS-5")
	assert_eq(_tries().map(func(one: Dictionary) -> String: return one["how"]),
		[RideLab.LEFT, RideLab.LEFT])


func test_a_ride_back_after_a_crossing_or_a_block_still_counts() -> void:
	_start("DEPLOY-30")
	_walk(_lane["far"] - 2.0)
	_walk(_lane["lip"] + 1.0)
	_start("BLOCKS-5")
	_walk(_lane["lip"] + 0.5)
	_hop(_middle(1), 12.0)
	_hop(_lane["lip"] + 0.5, 12.0)
	_start("BLOCKS-5")
	assert_eq(_tries().map(func(one: Dictionary) -> String: return one["how"]),
		[RideGate.CROSSED, RideLab.AGAIN])


## The lip's own face holds them close to it all the way down.
func test_a_fall_right_at_the_lip_is_a_try() -> void:
	_start("BLOCKS-5")
	_walk(_lane["lip"] - 0.3, 2.0)
	_drop()
	assert_eq(_tries().map(func(one: Dictionary) -> String: return one["how"]), [RideLab.FELL])


func test_the_other_lanes_get_a_line_each() -> void:
	_start("RETRACT-20")
	_walk(_lane["far"] - 5.0)
	_start("RETRACT-20")
	_walk(_lane["lip"] + 1.0)
	_start("DEPLOY-30")
	_walk(_lane["far"] - 5.0)
	_start("DEPLOY-30")
	_walk(_lane["lip"] + 1.0)
	_fly(_lane["lip"] - 9.0, 11.0)
	_drop()
	_start("DEPLOY-30")
	var said := _lines()
	assert_string_starts_with(said, "No try at the stepping blocks")
	assert_string_contains(said, "RETRACT-20: 2 tries, 1 crossed, 1 left for another start.")
	assert_string_contains(said, "DEPLOY-30: 2 tries, 1 crossed, 1 fell.")
	assert_false(said.contains("Try 1"), "block by block is for the blocks")


func test_a_fall_beside_the_far_floor_is_no_crossing() -> void:
	_start("DEPLOY-30")
	_walk(_lane["lip"] + 1.0)
	_fly(_lane["far"] - 3.0, 35.0, 12.0)
	_drop()
	assert_eq(_tries()[0]["how"], RideLab.FELL)


func test_jumps_on_the_other_lanes_are_not_counted() -> void:
	_cross_five()
	_start("DEPLOY-30")
	_walk(_lane["lip"] + 1.0)
	_hop(_lane["far"] - 1.0, 40.0)
	assert_string_starts_with(_lines(), "4 of 4 jumps landed")


func test_the_report_answers_the_gate_lab() -> void:
	_cross_five()
	var lines: Array[String] = RideReport.answers(LabSurvey.of)["gate-lab"].call(_ride.table())
	assert_string_starts_with(lines[0], "4 of 4 jumps landed")


## Every one of them came down on something: that they went over a block takes nothing off.
func test_a_landing_past_a_block_is_a_landing() -> void:
	_start("BLOCKS-3")
	_walk(_lane["lip"] + 1.0)
	_hop(_middle(1), 12.0)
	_hop(_middle(3), 25.0)
	_hop(_lane["far"] - 1.0, 25.0)
	var said := _lines()
	assert_string_starts_with(said, "3 of 3 jumps landed, 2 of them over a block.")
	assert_string_contains(said, "over block 2 to block 3 (0.0 s, off at 25.0), over block 4 to the far floor.")


func test_two_blocks_skipped_in_one_jump() -> void:
	_start("BLOCKS-3")
	_walk(_lane["lip"] + 1.0)
	_hop(_middle(3), 34.0)
	assert_string_contains(_lines(), "over blocks 1 and 2 to block 3")


## The R key on the way down: under the blocks' tops with nothing below, they had missed.
func test_a_restart_on_the_way_down_is_a_miss() -> void:
	_start("BLOCKS-3")
	_walk(_lane["lip"] + 1.0)
	_hop(_middle(1), 12.0)
	_fly(_edge(2, 1.0) + 0.8, 9.0)
	_ride.go(Vector3(_ride.at.x, -3.0, _ride.at.z), 15.0, _cells(0))
	_start("BLOCKS-3")
	var said := _lines()
	assert_eq(_tries()[0]["how"], RideLab.FELL)
	assert_string_starts_with(said, "1 of 2 jumps landed.")
	assert_string_contains(said, "BLOCKS-3: 1 try, 0 crossed, 1 fell. 1 of 2 jumps landed.")
	assert_string_contains(said, "then 0.8 m short of block 2.")


## Still over the tops, nobody can say where it would have come down.
func test_a_jump_cut_off_in_the_air_is_neither() -> void:
	_start("BLOCKS-3")
	_walk(_lane["lip"] + 1.0)
	_hop(_middle(1), 12.0)
	_ride.go(Vector3(_ride.at.x, 1.5, _edge(1, -1.0) - 1.0), 12.0, _cells(0))
	_start("BLOCKS-3")
	var said := _lines()
	assert_string_starts_with(said, "1 of 1 jump landed, 1 more cut off in the air.")
	assert_string_contains(said, "block 1 (0.0 s, off at 11.0), then still in the air.")


func test_jumps_that_were_all_cut_off_are_still_jumps() -> void:
	for i in 2:
		_start("BLOCKS-3")
		_walk(_lane["lip"] + 1.0)
		_ride.go(Vector3(_ride.at.x, 1.5, _lane["lip"] - 1.0), 12.0, _cells(0))
	_start("BLOCKS-3")
	assert_string_starts_with(_lines(), "2 jumps at the blocks, cut off in the air.")


func test_a_hop_on_the_block_when_the_ride_ends_is_no_jump() -> void:
	_start("BLOCKS-3")
	_walk(_lane["lip"] + 1.0)
	_hop(_middle(1), 12.0)
	_ride.go(Vector3(_ride.at.x, 1.0, _middle(1) - 0.2), 5.0, _cells(0))
	assert_string_starts_with(_lines(), "1 of 1 jump landed. A recording")


func test_falls_on_the_way_back() -> void:
	_start("BLOCKS-3")
	_walk(_lane["lip"] + 1.0)
	_hop(_middle(1), 12.0)
	_fly(_lane["lip"] - 1.9, 3.0)
	_drop()
	_start("BLOCKS-3")
	_walk(_lane["lip"] + 1.0)
	_hop(_middle(1), 12.0)
	_hop(_middle(2), 12.0)
	_fly(_edge(2, 1.0) + 1.2, 3.0)
	_drop()
	var said := _lines()
	assert_string_contains(said, "then 1.9 m short of the near floor, going back.")
	assert_string_contains(said, "then 1.8 m short of block 1, going back.")


func test_a_way_back_is_told_as_one() -> void:
	_start("BLOCKS-5")
	_walk(_lane["lip"] + 0.5)
	_hop(_middle(1), 12.0)
	_hop(_middle(2), 12.0)
	_hop(_middle(1), 12.0)
	_hop(_lane["lip"] + 0.5, 12.0)
	_start("BLOCKS-5")
	var said := _lines()
	assert_string_starts_with(said, "4 of 4 jumps landed, 2 of them going back.")
	assert_string_contains(said, "back on block 1 (0.0 s, off at 12.0), back on the near floor.")


func test_a_fall_off_the_back_of_the_near_floor_is_told_as_that() -> void:
	for ends_at: float in [_lab.place.fall_y - 0.1, -2.8]:
		_start("BLOCKS-3")
		_walk(_lane["lip"] + 5.0)
		_walk(3.0)
		_fly(9.0, 11.0)
		_ride.go(Vector3(_ride.at.x, ends_at, 9.0), 15.0, _cells(0))
	_start("BLOCKS-3")
	assert_eq(_tries().map(func(one: Dictionary) -> String: return one["how"]),
		[RideLab.FELL, RideLab.FELL])
	var said := _lines()
	assert_string_contains(said, "Try 1 fell: off the back of the near floor at 11.0 m/s.")
	assert_string_contains(said, "Try 2 fell: off the back of the near floor at 11.0 m/s.")
	assert_string_starts_with(said, "No jump at the blocks.")
	assert_false(said.contains("short of"))


func test_a_jump_from_well_before_the_lip_says_so() -> void:
	_start("BLOCKS-3")
	_walk(_lane["lip"] + 6.0)
	_fly(_edge(1, 1.0) + 0.5, 11.0)
	_drop()
	assert_string_contains(_lines(), "Try 1 fell: off 6.0 m before the lip at 11.0 m/s, then 0.5 m short")


func test_going_out_on_a_bridge_and_back_is_a_try() -> void:
	_start("DEPLOY-20")
	_walk(_lane["lip"] - 7.0)
	_walk(_lane["lip"] + 3.0)
	_start("DEPLOY-20")
	assert_eq(_tries().map(func(one: Dictionary) -> String: return one["how"]), [RideLab.AGAIN])


## Behind the wall there is floor: nothing is left to land on.
func test_a_wall_is_passed_in_the_air_too() -> void:
	_start("RETRACT-20")
	_walk(_lane["lip"] + 5.0)
	_fly(_lane["far"] - 1.0, 20.0)
	_ride.at.y = 1.0
	_ride.stay(TICK, Vector3(0, 1, -20), _cells(0))
	_start("RETRACT-20")
	assert_eq(_tries()[0]["how"], RideGate.CROSSED)

extends GutTest
## The kitchen's own answers (issue #26): the big gap, the stairs and the circling before the gap.
## The rides are made row by row on the shipped sidecar's geometry.

const Maker := preload("res://tests/fixtures/ride_maker.gd")

var _place: RidePlace


func before_all() -> void:
	_place = RidePlace.for_ride("kitchen")


func _ride(start := Vector3(0, 0, -112)) -> Maker:
	return Maker.new(_place, start)


## Off the lip, down the gap and onto the far floor.
func _cross(ride: Maker, speed: float, cells := {}) -> Maker:
	ride.go(Vector3(15, 0, -149), speed, {"on_floor": 1}).go(Vector3(15, 2, -160), speed)
	ride.go(Vector3(15, 0, -200), speed, cells).go(Vector3(15, -4, -228), speed)
	return ride.stay(0.1, Vector3(0, 0, -speed), {"on_floor": 1})


func _back(ride: Maker) -> Maker:
	ride.at = Vector3(0, 1, -112)
	return ride


func test_the_gap_is_the_declared_barrier() -> void:
	var declared: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Kitchen.DECL_PATH))
	assert_eq(declared["spans"]["%s>%s" % [RideKitchen.NEAR, RideKitchen.FAR]]["decl"], "barrier")
	var gap := RideKitchen.gap(_place)
	assert_almost_eq(float(gap["lip"]) - float(gap["landing"]), 76.0, 0.001)
	for box in _place.boxes_at(0):
		var over: bool = box["low"].z < gap["lip"] and box["high"].z > gap["landing"]
		if over and box["low"].x < gap["right"] and box["high"].x > gap["left"]:
			fail_test("%s stands in the gap: the reader takes a landing on it for a crossing" % box["name"])


func test_each_try_ends_as_it_ended() -> void:
	var ride: Maker = _cross(_ride(), 30.0, {"riding": 1})
	_cross(_back(ride), 90.0)
	_back(ride).go(Vector3(0, 0, -149), 20.0, {"on_floor": 1}).go(Vector3(0, -7.5, -170), 20.0)
	ride.go(Vector3(0, -8.4, -171), 20.0).fall_to(Vector3(0, 1, -112))
	ride.go(Vector3(0, 0, -149), 20.0, {"on_floor": 1}).go(Vector3(0, 1, -155), 15.0)
	ride.catch_to(Vector3(0, 1, 0))
	ride.go(Vector3(0, 0, -149), 20.0, {"on_floor": 1}).go(Vector3(0, 1, -155), 12.0)
	var tries := RideKitchen.tries(ride.trail())
	var ends := tries.map(func(t: Dictionary) -> String: return t["how"])
	# The two crossings are followed by a bare jump back, which this file cannot explain; the tries
	# had already landed.
	assert_eq(ends, [
		RideKitchen.BY_WALL, RideKitchen.NO_WALL, RideTrail.FALL, RideTrail.CATCH,
		RideLaps.UNFINISHED,
	])
	assert_almost_eq(float(tries[0]["speed"]), 29.5, 0.6)
	assert_almost_eq(float(tries[0]["wall"]), 40.0 / 30.0, 0.05)
	assert_almost_eq(float(tries[2]["out"]), 21.0, 0.3)


func test_leaning_over_the_lip_is_no_try_and_turning_back_is_one() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -150.3), 11.0, {"on_floor": 1})
	ride.go(Vector3(0, 0, -145), 11.0, {"on_floor": 1})
	assert_eq(RideKitchen.tries(ride.trail()).size(), 0)
	ride.go(Vector3(0, 1, -155), 11.0).go(Vector3(0, 0, -145), 11.0)
	var tries := RideKitchen.tries(ride.stay(0.1, Vector3.ZERO, DOWN).trail())
	assert_eq(tries.size(), 1)
	assert_eq(tries[0]["how"], RideKitchen.TURNED_BACK)
	assert_almost_eq(float(tries[0]["out"]), 5.0, 0.01, "as far as they got")


## Up to a metre past the lip, with the feet no lower than the floor's edge, is still a hop there.
func test_a_hop_at_the_edge_is_a_try_from_a_metre_on() -> void:
	var ground := Vector3(0, 0, -149.5)
	for past: float in [0.95, 1.05]:
		var ride: Maker = _ride().go(ground, 8.0, DOWN).go(Vector3(0, 1, -150 - past), 5.0)
		var hows := _hows(ride.go(ground, 5.0).stay(0.1, Vector3.ZERO, DOWN))
		assert_eq(hows, [] if past < 1.0 else [RideKitchen.TURNED_BACK], "%.2f m past the lip" % past)
	for under: float in [0.1, 0.2]:
		var ride: Maker = _ride().go(ground, 8.0, DOWN).go(Vector3(0, -under, -150.5), 5.0)
		var hows := _hows(ride.catch_to(Vector3(0, 1, 0)))
		assert_eq(hows, [] if under < RidePlace.TOP else [RideTrail.CATCH], "%.1f m under it" % under)


## Off the rug's open side and past the lip's plane while falling: no try at the gap.
func test_falling_off_the_rug_s_side_is_no_try() -> void:
	var ride: Maker = _ride().go(Vector3(-24, 0, -140), 20.0).go(Vector3(-24, -6.5, -160), 20.0)
	assert_eq(RideKitchen.tries(ride.fall_to(Vector3(0, 1, -112)).trail()).size(), 0)


## Hops from step to step of the first stair, `steps` counted from 1, the way a rider lands.
func _hops(ride: Maker, steps: Array) -> Maker:
	for step: int in steps:
		var box := _place.box_named("StairA_%d" % (step - 1))
		var center: Vector3 = box["center"]
		var size: Vector3 = box["size"]
		var tread := Vector3(center.x + size.x / 2 - 3.0, center.y + size.y / 2, -300)
		ride.go((ride.at + tread) / 2 + Vector3(0, 2, 0), 12.0).go(tread, 12.0, {})
		ride.stay(0.02, Vector3(-11, 0, 0), {"on_floor": 1})
	return ride


func test_the_stairs_count_steps_landed_in_a_row() -> void:
	var ride: Maker = _hops(_ride(Vector3(-104, -4, -300)), [1, 2, 3, 3, 4, 6, 7, 8, 9, 10])
	ride.go(Vector3(-160, 8, -285), 20.0).go(Vector3(-160, -11, -285), 20.0)
	ride.fall_to(Vector3(-175, 19.5, -300))
	_hops(ride, range(11, 23)).go(Vector3(-251, 43, -300), 11.0)
	ride.go(Vector3(-252, 41, -300), 11.0).stay(0.1, Vector3.ZERO, {"on_floor": 1})
	var climbs := RideKitchen.climbs(ride.trail())
	assert_eq(climbs.size(), 2)
	assert_eq(climbs[0]["stair"], "StairA")
	assert_eq([climbs[0]["first"], climbs[0]["highest"], climbs[0]["of"]], [1, 10, 22])
	assert_eq(climbs[0]["in_a_row"], 5, "6 to 10; the double landing on 3 and the missed 5 break it")
	assert_eq([climbs[0]["repeated"], climbs[0]["missed"]], [1, 1])
	assert_eq(climbs[0]["how"], RideTrail.FALL)
	assert_eq([climbs[1]["first"], climbs[1]["highest"], climbs[1]["in_a_row"]], [11, 22, 12])
	assert_eq(climbs[1]["how"], RideKitchen.CLIMBED)


func test_jumping_down_off_a_stair_is_no_climb() -> void:
	var ride: Maker = _hops(_ride(Vector3(-104, -4, -300)), [1, 2])
	ride.go(Vector3(-100, -4, -300), 11.0).stay(0.1, Vector3.ZERO, {"on_floor": 1})
	assert_eq(RideKitchen.climbs(ride.trail())[0]["how"], RideKitchen.LEFT)


## A circle in the air: `turns` turns of `radius` m at `speed` m/s, one row a tick.
func _circle(ride: Maker, turns: float, radius: float, speed: float, side := 1.0) -> Maker:
	var center := ride.at + Vector3(radius * side, 0, 0)
	var count := roundi(turns * TAU * radius / speed * 120.0)
	for i in count:
		var angle := turns * TAU * (i + 1) / count
		var to := center + Vector3(-cos(angle) * side, 0, -sin(angle)) * radius
		var velocity := Vector3(sin(angle) * side, 0, -cos(angle)) * speed
		ride.at = to
		ride.stay(1.0 / 120.0, velocity)
	return ride


func test_circling_is_a_full_turn_or_more_one_way() -> void:
	var ride: Maker = _ride(Vector3(-8, 0, -50)).go(Vector3(-8, 0, -110), 11.0)
	_circle(ride, 3.0, 8.0, 25.0).go(Vector3(-8, 0, -149), 25.0).go(Vector3(-8, 2, -160), 25.0)
	var circling := RideKitchen.circling(ride.trail())
	assert_almost_eq(float(circling["seconds"]), 3.0 * TAU * 8.0 / 25.0, 0.55)
	assert_almost_eq(float(circling["turns"]), 3.0, 0.1)
	assert_almost_eq(float(circling["speed"]), 25.0, 0.1)
	assert_eq(circling["before_try"], 1)


func test_weaving_and_half_a_turn_are_not_circling() -> void:
	var ride: Maker = _ride(Vector3(-8, 0, -20))
	for i in 6:
		_circle(ride, 0.4, 6.0, 20.0, 1.0 if i % 2 == 0 else -1.0)
	assert_true(RideKitchen.circling(ride.trail()).is_empty())


func test_circling_left_counts_as_much_and_a_reset_ends_it() -> void:
	var ride: Maker = _circle(_ride(Vector3(8, 0, -110)), 2.0, 6.0, 20.0, -1.0)
	assert_almost_eq(float(RideKitchen.circling(ride.trail())["turns"]), 2.0, 0.1)
	ride.catch_to(Vector3(8, 0, -110))
	_circle(ride, 1.5, 6.0, 20.0, -1.0)
	assert_almost_eq(float(RideKitchen.circling(ride.trail())["turns"]), 2.0, 0.1)


func test_the_lines_say_the_answer_first() -> void:
	var ride: Maker = _cross(_ride(), 30.0, {"riding": 1})
	_back(ride).go(Vector3(0, 0, -149), 20.0, {"on_floor": 1}).go(Vector3(0, -8.3, -171), 20.0)
	var lines := RideKitchen.lines(ride.fall_to(Vector3(0, 1, -112)).trail())
	assert_eq(
		lines[0], "The 76 m gap: 2 tries, 1 crossed (1 by wall ride, 0 without), 1 fell, 0 caught."
	)
	assert_string_contains(lines[1], "Try 1 (loop 0): crossed by wall ride, 1.3 s on the wall,")
	assert_string_contains(lines[1], "m/s at the lip.")
	assert_string_contains(lines[2], "Try 2 (loop 0): fell 21 m past the lip,")
	assert_has(lines, "The stairs: no tries.")
	assert_has(lines, "No circling before the gap.")
	assert_has(lines, "No lap finished. 1 fall, 0 catches. Loops ridden: 0.")


func test_circling_ends_where_they_turn_back() -> void:
	var ride: Maker = _circle(_ride(Vector3(-8, 0, -110)), 2.0, 8.0, 25.0)
	_circle(ride, 1.0, 8.0, 25.0, -1.0)
	var circling := RideKitchen.circling(ride.trail())
	assert_almost_eq(float(circling["seconds"]), 2.0 * TAU * 8.0 / 25.0, 0.55)


## A ride that turns at 360° a second from heading to heading, in degrees.
func _steer(ride: Maker, headings: Array, heading := 0) -> Maker:
	for next: int in headings:
		while heading != next:
			heading = move_toward(heading, next, 3)
			ride.at += Vector3.FORWARD.rotated(Vector3.UP, -deg_to_rad(heading)) * 0.2
			ride.stay(1.0 / 120.0, Vector3.FORWARD.rotated(Vector3.UP, -deg_to_rad(heading)) * 24.0)
	return ride


## 42° back is a wobble in one circling, 48° back ends it: then the longest is one side of it.
func test_circling_survives_a_wobble_and_not_a_turn_back() -> void:
	var wobble: Maker = _steer(_ride(Vector3(0, 0, -110)), [540, 498, 1050])
	assert_almost_eq(float(RideKitchen.circling(wobble.trail())["turns"]), 1050 / 360.0, 0.05)
	var back: Maker = _steer(_ride(Vector3(0, 0, -110)), [600, 552, 1080])
	assert_almost_eq(float(RideKitchen.circling(back.trail())["turns"]), 600 / 360.0, 0.05)


## L sends the rider back still moving, unlike a fall or a catch.
func test_l_while_circling_ends_it() -> void:
	var ride: Maker = _steer(_ride(Vector3(0, 0, -110)), [540])
	ride.at = Vector3(0, 1, -112)
	ride.loop = 1
	var again: Maker = _steer(ride, [1080], 540)
	assert_almost_eq(float(RideKitchen.circling(again.trail())["turns"]), 540 / 360.0, 0.05)


func test_circling_past_the_gap_is_not_counted() -> void:
	var ride: Maker = _circle(_ride(Vector3(-8, -4, -300)), 2.0, 8.0, 25.0)
	assert_true(RideKitchen.circling(ride.trail()).is_empty())


func test_circling_after_a_try_leads_to_the_next_one() -> void:
	var ride: Maker = _ride(Vector3(-8, 0, -140)).go(Vector3(-8, 0, -149), 25.0)
	ride.go(Vector3(-8, -8.3, -171), 20.0).fall_to(Vector3(-8, 1, -112))
	_circle(ride, 2.0, 8.0, 25.0).go(Vector3(-8, 0, -149), 25.0).go(Vector3(-8, 2, -160), 25.0)
	assert_eq(RideKitchen.circling(ride.trail())["before_try"], 2)


func test_the_stairs_line_counts_climbs_and_falls() -> void:
	var ride: Maker = _hops(_ride(Vector3(-104, -4, -300)), [1, 2, 3])
	ride.go(Vector3(-160, 8, -285), 20.0).go(Vector3(-160, -11, -285), 20.0)
	var lines := RideKitchen.lines(ride.fall_to(Vector3(-175, 19.5, -300)).trail())
	assert_has(lines, "The stairs: 1 try, 0 climbed, 1 fell; at most 3 steps in a row, one landing each.")


const DOWN := {"on_floor": 1}
const LIP := Vector3(0, 0, -150.2)  ## the feet still find the edge here


func _hows(ride: Maker) -> Array:
	return RideKitchen.tries(ride.trail()).map(func(t: Dictionary) -> String: return t["how"])


func test_the_gap_s_two_edges_never_erode() -> void:
	for edge: String in [RideKitchen.NEAR, RideKitchen.FAR]:
		assert_eq(_place.box_named(edge)["erode"], {}, edge)


## Nobody who stands at the edge has tried the gap, however the wait ends.
func test_standing_at_the_edge_is_no_try() -> void:
	assert_eq(_hows(_ride().go(LIP, 8.0, DOWN).catch_to(Vector3(0, 1, 0))), [], "caught there")
	var skipped: Maker = _ride().go(LIP, 8.0, DOWN)
	skipped.at = Vector3(0, 1, 0)
	skipped.loop = 1
	assert_eq(_hows(skipped.stay(0.1)), [], "left with L")
	assert_eq(_hows(_ride().go(LIP, 8.0, DOWN).stay(0.5, Vector3.ZERO, DOWN)), [], "the file ends")
	var caught := RideKitchen.lines(_ride().go(LIP, 8.0, DOWN).catch_to(Vector3(0, 1, 0)).trail())
	assert_eq(caught[0], "The 76 m gap: no tries.")
	assert_true(caught.any(func(l: String) -> bool: return l.begins_with("Caught at 150 m, last on RugEnd_1")))


## Walking to the very edge, the capsule leaves the floor for a few ticks and sinks onto the edge.
func test_settling_onto_the_edge_is_no_try() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -149.9), 8.0, DOWN).go(Vector3(0, -0.02, -150.13), 8.0)
	assert_eq(_hows(ride.stay(1.0, Vector3.ZERO, DOWN).catch_to(Vector3(0, 1, 0))), [])


## Hopping on the spot at the edge leaves it by a hand's breadth, and lands there again.
func test_hopping_on_the_spot_at_the_edge_is_no_try() -> void:
	var ride: Maker = _ride().go(LIP, 8.0, DOWN).go(LIP + Vector3.UP, 5.0)
	assert_eq(_hows(ride.catch_to(Vector3(0, 1, 0))), [])
	assert_eq(_hows(_ride().go(LIP, 8.0, DOWN).go(LIP + Vector3(0, -7, -0.3), 10.0)), [RideTrail.FALL])


## The walk to the edge says nothing about the jump from it.
func test_the_speed_at_the_lip_is_the_one_they_leave_it_with() -> void:
	var ride: Maker = _ride().go(LIP, 8.0, DOWN).stay(1.0, Vector3.ZERO, DOWN)
	ride.go(Vector3(0, 2, -165), 17.0).go(Vector3(0, -8.3, -171), 17.0).fall_to(Vector3(0, 1, -112))
	var tries := RideKitchen.tries(ride.trail())
	assert_eq(tries.size(), 1)
	assert_almost_eq(float(tries[0]["speed"]), 17.0 * 14.8 / Vector2(14.8, 2).length(), 0.1)


## Turned round in the air and back over the rug, but not down on it: out they go again.
func test_a_try_turns_back_only_by_landing() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -149), 20.0, DOWN).go(Vector3(0, 3, -156), 20.0)
	ride.go(Vector3(0, 4, -149), 20.0).go(Vector3(0, -8.3, -171), 20.0)
	assert_eq(_hows(ride.fall_to(Vector3(0, 1, -112))), [RideTrail.FALL])


## Back from the far floor and into the gap is a fall, not a try at crossing it.
func test_running_back_into_the_gap_is_no_try() -> void:
	var ride: Maker = _cross(_ride(), 30.0).go(Vector3(15, -4, -227), 11.0, DOWN)
	ride.go(Vector3(15, -11, -215), 20.0)
	assert_eq(_hows(ride.fall_to(Vector3(0, 1, -112))), [RideKitchen.NO_WALL])


## Off the side and round the corner under the lip: they never set out over the gap.
func test_dropping_round_the_rug_s_corner_is_no_try() -> void:
	var ride: Maker = _ride().go(Vector3(-24, 0, -145), 20.0).go(Vector3(-24, -5, -149), 20.0)
	ride.go(Vector3(-18, -5.5, -152), 20.0).go(Vector3(-18, -8.4, -153), 20.0)
	assert_eq(_hows(ride.fall_to(Vector3(0, 1, -112))), [])


## The doors run on before the lip and past the far edge: a hand on them there carried nobody over.
func test_only_the_wall_over_the_gap_counts() -> void:
	var wall := {"riding": 1}
	var ride: Maker = _ride().go(Vector3(15, 0, -140), 30.0, DOWN).go(Vector3(15, 3, -149), 30.0, wall)
	ride.go(Vector3(15, 2, -227), 90.0).go(Vector3(15, 1, -250), 30.0, wall)
	var tries := RideKitchen.tries(ride.go(Vector3(15, -4, -260), 30.0).stay(0.1, Vector3.ZERO, DOWN).trail())
	assert_eq(tries.map(func(t: Dictionary) -> String: return t["how"]), [RideKitchen.NO_WALL])
	assert_almost_eq(float(tries[0]["wall"]), 0.0, 0.05)
	# A short ride is still a wall ride.
	ride = _ride().go(Vector3(15, 0, -149), 30.0, DOWN).go(Vector3(15, 2, -190), 90.0)
	ride.go(Vector3(15, 2, -205), 30.0, wall).go(Vector3(15, -4, -230), 30.0).stay(0.1, Vector3.ZERO, DOWN)
	tries = RideKitchen.tries(ride.trail())
	assert_eq(tries[0]["how"], RideKitchen.BY_WALL)
	assert_almost_eq(float(tries[0]["wall"]), 0.5, 0.03)


## Over all 76 m and past the floor behind them: neither a crossing nor a failure to reach it.
func test_flying_past_the_landing_is_told_apart() -> void:
	var over: Maker = _ride().go(Vector3(19, 0, -149), 40.0, DOWN).go(Vector3(19, 8, -200), 60.0)
	over.go(Vector3(19, -10.1, -290), 60.0).fall_to(Vector3(0, 1, -112))
	over.go(Vector3(19, 0, -149), 40.0, DOWN).go(Vector3(19, 8, -230), 60.0).catch_to(Vector3(0, 1, -112))
	var lines := RideKitchen.lines(over.trail())
	assert_eq(lines[0], "The 76 m gap: 2 tries, 0 crossed (0 by wall ride, 0 without), 2 cleared but "
		+ "flew past the landing, 0 fell, 0 caught.")
	assert_string_starts_with(
		lines[1], "Try 1 (loop 0): cleared the gap, flew past the landing, fell 64 m on, "
	)
	assert_string_starts_with(
		lines[2], "Try 2 (loop 0): cleared the gap, flew past the landing, caught 4 m on, "
	)
	# Under the far floor's edge they never got over it.
	var short: Maker = _ride().go(Vector3(15, 0, -149), 40.0, DOWN).go(Vector3(15, 5, -200), 60.0)
	short.go(Vector3(22, -6, -227), 60.0).go(Vector3(22, -10.1, -229), 60.0)
	assert_string_contains(
		RideKitchen.lines(short.fall_to(Vector3(0, 1, -112)).trail())[1], "fell 79 m past the lip"
	)


## A flight is climbed when the feet are off its last step and on the floor it leads to, jump or no.
func test_running_off_the_last_step_has_climbed_it() -> void:
	var ride: Maker = _hops(_ride(Vector3(-104, -4, -300)), range(1, 23))
	ride.go(Vector3(-247, 41, -300), 11.0, DOWN).go(Vector3(-270, 41, -300), 11.0, DOWN)
	ride.catch_to(Vector3(-175, 19.5, -300))
	var climbs := RideKitchen.climbs(ride.trail())
	assert_eq(climbs.map(func(c: Dictionary) -> String: return c["how"]), [RideKitchen.CLIMBED])
	var lines := RideKitchen.lines(ride.trail())
	assert_has(lines, "The stairs: 1 try, 1 climbed, 0 fell; at most 22 steps in a row, one landing each.")
	assert_true(lines.any(func(l: String) -> bool: return ", last on ChairSeat_0 " in l), "%s" % [lines])


func test_going_down_the_stairs_is_no_try() -> void:
	var ride: Maker = _ride(Vector3(-260, 41, -300)).go(Vector3(-249, 41, -300), 11.0, DOWN)
	ride.go(Vector3(-246, 41, -300), 11.0, DOWN)
	_hops(ride, [21, 20, 19]).go(Vector3(-160, 8, -285), 20.0).go(Vector3(-160, -11, -285), 20.0)
	ride.fall_to(Vector3(-175, 19.5, -300))
	assert_eq(RideKitchen.climbs(ride.trail()), [] as Array[Dictionary])


## A marker stands on the flight. Waiting on it is no try; jumping for the next step and missing is.
func test_a_respawn_on_the_stairs_is_a_try_once_they_jump_from_it() -> void:
	var ride: Maker = _hops(_ride(Vector3(-175, 20.5, -300)), [12]).stay(1.0, Vector3.ZERO, DOWN)
	var waited: Maker = _hops(_ride(Vector3(-175, 20.5, -300)), [12]).stay(1.0, Vector3.ZERO, DOWN)
	assert_eq(RideKitchen.climbs(waited.catch_to(Vector3(0, 1, 0)).trail()), [] as Array[Dictionary])
	ride.go(ride.at + Vector3(0, 2, 4), 12.0).go(ride.at + Vector3(0, -30, 8), 30.0)
	var climbs := RideKitchen.climbs(ride.fall_to(Vector3(-175, 19.5, -300)).trail())
	assert_eq(climbs.size(), 1)
	assert_eq([climbs[0]["how"], climbs[0]["first"], climbs[0]["highest"]], [RideTrail.FALL, 12, 12])


## Bobbing on the step is waiting too: a jump takes them more than 0.3 m off it.
func test_a_jump_from_a_step_is_more_than_a_hop() -> void:
	for up: float in [RideTrail.HOP - 0.02, RideTrail.HOP + 0.02]:
		var ride: Maker = _hops(_ride(Vector3(-175, 20.5, -300)), [12])
		ride.go(ride.at + Vector3.UP * up, 3.0).go(ride.at - Vector3.UP * up, 3.0)
		var climbs := RideKitchen.climbs(ride.catch_to(Vector3(0, 1, 0)).trail())
		assert_eq(climbs.size(), 0 if up < RideTrail.HOP else 1, "%.2f m up" % up)


## Off the flight's side and down.
func _climbs_then_off(ride: Maker) -> Array[Dictionary]:
	ride.go(ride.at + Vector3(0, 2, 15), 20.0).go(Vector3(ride.at.x, -11, -285), 30.0)
	return RideKitchen.climbs(ride.fall_to(Vector3(-175, 19.5, -300)).trail())


## From the marker on the flight: `steps` they land on, and the tries they are.
func test_a_try_begins_at_the_step_they_climb_from() -> void:
	var tries := {
		[12, 11]: [], [12, 11, 11]: [],  # down, and once more on the same step
		[12, 12]: [[12, 12, 1, 1]],  # two jumps for the next step that missed it
		[12, 13]: [[12, 13, 2, 0]],
		[12, 11, 12, 13]: [[11, 13, 3, 0]], [12, 11, 10, 11]: [[10, 11, 2, 0]],
		[12, 13, 11, 12]: [[12, 13, 2, 1]],  # back down in the middle of a climb is part of it
	}
	for steps: Array in tries:
		var climbs := _climbs_then_off(_hops(_ride(Vector3(-175, 20.5, -300)), steps))
		assert_eq(climbs.map(func(c: Dictionary) -> Array:
			return [c["first"], c["highest"], c["in_a_row"], c["repeated"]]
		), tries[steps], "%s" % [steps])


## Down from the chair, then up again: the way down is no part of the climb.
func test_turning_round_on_the_stairs_starts_the_climb_there() -> void:
	var ride: Maker = _ride(Vector3(-260, 41, -300)).go(Vector3(-246, 41, -300), 11.0, DOWN)
	_hops(ride, [21, 20, 19, 20, 21, 22]).go(Vector3(-251, 43, -300), 11.0)
	ride.go(Vector3(-252, 41, -300), 11.0).stay(0.1, Vector3.ZERO, DOWN)
	assert_has(RideKitchen.lines(ride.trail()),
		"StairA (loop 0): climbed, steps 19 to 22 of 22, 4 in a row, 0 landed on again, 0 missed.")


## L puts them on a step of the same flight, already standing: that is the next go, not the last one.
func test_a_respawn_straight_onto_a_step_ends_the_climb() -> void:
	var ride: Maker = _hops(_ride(Vector3(-104, -4, -300)), [1, 2, 3])
	var third := ride.at
	_hops(ride, [4, 5, 6, 7, 8, 9])
	ride.at = third
	ride.loop = 1
	_hops(ride.stay(0.5, Vector3.ZERO, DOWN), [4, 5])
	var climbs := RideKitchen.climbs(ride.trail())
	assert_eq(climbs.map(func(c: Dictionary) -> Array: return [c["how"], c["first"], c["highest"]]), [
		[RideTrail.SKIP, 1, 9], [RideLaps.UNFINISHED, 3, 5]
	])


## Turns at `rates` degrees a second, a tenth of a second each, and gives back how long it took.
func _spin(ride: Maker, rates: Array, heading := 0.0) -> float:
	for rate: float in rates:
		for i in 12:
			heading += rate / 120.0
			var way := Vector3.FORWARD.rotated(Vector3.UP, -deg_to_rad(heading))
			ride.at += way * 0.15
			ride.stay(1.0 / 120.0, way * 18.0)
	return rates.size() * 0.1


## Straight, round and round, straight on: the straights are no part of it, whatever the shape.
func test_circling_is_timed_to_a_tenth_of_a_second() -> void:
	var steady: Array = []
	steady.resize(37)
	steady.fill(240.0)
	var slowing: Array = range(400, 80, -10).map(func(rate: int) -> float: return float(rate))
	var growing := slowing.duplicate()
	growing.reverse()
	for shape: Array in [steady, slowing, growing]:
		for before: float in [2.0, 2.3]:
			var ride: Maker = _ride(Vector3(0, 0, -60)).go(Vector3(0, 0, -60 - before * 18.0), 18.0)
			var lasted := _spin(ride, shape)
			var turned: float = shape.reduce(func(sum: float, rate: float) -> float: return sum + rate) * 0.1
			var way := Vector3.FORWARD.rotated(Vector3.UP, -deg_to_rad(turned))
			for i in 60:
				ride.at += way * 0.15
				ride.stay(1.0 / 120.0, way * 18.0)
			var circling := RideKitchen.circling(ride.trail())
			assert_almost_eq(float(circling["seconds"]), lasted, 0.1)
			assert_almost_eq(float(circling["turns"]), turned / 360.0, 0.05)


## Just over one turn is one, however the half seconds it is looked at in happen to fall.
func test_one_full_turn_is_enough() -> void:
	for before: float in [1.0, 1.1, 1.2, 1.3, 1.4]:
		var ride: Maker = _ride(Vector3(0, 0, -60)).go(Vector3(0, 0, -60 - before * 18.0), 18.0)
		_spin(ride, [90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90,
			90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90])
		assert_almost_eq(float(RideKitchen.circling(ride.trail()).get("turns", 0.0)), 1.025, 0.03, "%s" % before)


## A way over the ground from legs of [degrees a second, ticks], at 18 m/s, `down` metres a tick.
func _legs(ride: Maker, legs: Array, down := 0.0, heading := 90.0) -> Maker:
	for leg: Array in legs:
		for i: int in leg[1]:
			heading += leg[0] / 120.0
			var way := Vector3.FORWARD.rotated(Vector3.UP, -deg_to_rad(heading))
			ride.at += way * 0.15 + Vector3.DOWN * down
			ride.stay(1.0 / 120.0, way * 18.0)
	return ride


func _open_floor() -> Maker:
	return _ride(Vector3(0, 0, -60))


## Three circlings with a second straight on between them: the longest is told, first, last or
## between the others, wherever the half seconds fall.
func test_the_longest_of_several_circlings_is_told() -> void:
	for turns: Array in [[1.5, 3.0, 2.0], [3.0, 1.5, 2.0], [1.5, 2.0, 3.0]]:
		for before: int in [240, 251, 262, 273, 284, 295]:
			var ride: Maker = _legs(_open_floor(), [[0.0, before]])
			var began := 0
			for turn: float in turns:
				began = ride.rows if turn == 3.0 else began
				_legs(ride, [[240.0, roundi(turn * 180)], [0.0, 120]])
			var circling := RideKitchen.circling(ride.trail())
			var which := "%s after %d ticks" % [turns, before]
			assert_almost_eq(float(circling["turns"]), 3.0, 0.03, which)
			assert_almost_eq(float(circling["seconds"]), 4.5, 0.1, which)
			assert_almost_eq(int(circling["row"]), began, 12, which)


## Straight on for so long that half a second holds less than 15° ends it, wherever that falls.
## At 240° a second that is a straight of 53 ticks.
func test_circling_ends_with_less_than_15_degrees_in_half_a_second() -> void:
	for before in range(240, 300, 7):
		for straight: int in [51, 54]:
			var ride: Maker = _legs(_open_floor(), [
				[0.0, before], [240.0, 270], [0.0, straight], [240.0, 360], [0.0, 120]
			])
			assert_almost_eq(
				float(RideKitchen.circling(ride.trail())["turns"]), 3.5 if straight == 51 else 2.0, 0.05,
				"%d ticks straight, after %d" % [straight, before]
			)


## A recording that begins and stops in the middle of it, to the tick. Then more turns the other way:
## in less time it stays the longest, in more time it does not.
func test_circling_from_the_first_row_to_the_last() -> void:
	var ride: Maker = _legs(_open_floor(), [[240.0, 361]])
	var circling := RideKitchen.circling(ride.trail())
	assert_eq(circling["row"], 0)
	assert_almost_eq(float(circling["seconds"]), 3.0, 0.0001)
	assert_almost_eq(float(circling["turns"]), 2.0, 0.001)
	var faster: Maker = _legs(_open_floor(), [[240.0, 361], [-480.0, 270]])
	circling = RideKitchen.circling(faster.trail())
	assert_eq(circling["row"], 0)
	assert_almost_eq(float(circling["turns"]), 2.0, 0.001)
	circling = RideKitchen.circling(_legs(ride, [[-240.0, 900]]).trail())
	assert_almost_eq(float(circling["turns"]), 5.0, 0.03)
	assert_almost_eq(int(circling["row"]), 361, 12)


## Round and round off the rug and down: it ends where they fall, and the next one starts anew.
func test_a_fall_ends_the_circling() -> void:
	var ride: Maker = _legs(_ride(Vector3(-28, 0, -110)), [[240.0, 330]])
	_legs(ride, [[240.0, 30]], 0.22, 750.0).fall_to(Vector3(0, 1, -112))
	var circling := RideKitchen.circling(_legs(ride, [[240.0, 270]]).trail())
	assert_almost_eq(float(circling["turns"]), 2.0, 0.01)
	assert_almost_eq(float(circling["seconds"]), 3.0, 0.01)
	assert_eq(circling["before_try"], 0)


func test_just_under_one_turn_is_none() -> void:
	for before: int in [240, 262, 284]:
		var ride: Maker = _legs(_open_floor(), [[0.0, before], [240.0, 175], [0.0, 120]])
		assert_eq(RideKitchen.circling(ride.trail()), {}, "0.97 turns")


## A swing of 10° just before it is the way into it when less than 0.1 s of straight lies between.
func test_a_swing_0_1_s_before_the_circling_is_no_part_of_it() -> void:
	for between: int in [10, 14]:
		var ride: Maker = _legs(_open_floor(), [
			[0.0, 115], [240.0, 5], [0.0, between], [240.0, 360], [0.0, 120]
		])
		var began: int = RideKitchen.circling(ride.trail())["row"]
		assert_eq(began < 115, between == 10, "%d ticks between, from row %d" % [between, began])


## Eight steps up, and on each the feet sink over the nose and come back before the next jump.
func test_sinking_over_a_step_s_nose_is_no_second_landing() -> void:
	var ride: Maker = _ride(Vector3(-104, -4, -300))
	for step in range(1, 9):
		_hops(ride, [step])
		for i in 3:
			ride.go(ride.at + Vector3(-0.1, -0.06, 0), 11.0).go(ride.at + Vector3(0, 0.06, 0), 11.0)
			ride.stay(0.02, Vector3(-11, 0, 0), DOWN)
	var climb := RideKitchen.climbs(ride.trail())[0]
	assert_eq([climb["in_a_row"], climb["repeated"], climb["missed"]], [8, 0, 0])


## Off the lip beside the floor's x range, and back in: the first row past the lip decides nothing.
func test_steering_back_in_over_the_gap_is_a_try() -> void:
	var out: Maker = _ride().go(Vector3(-20.9, 0, -149), 30.0, DOWN).go(Vector3(-22, 2, -160), 30.0)
	out.go(Vector3(-15, -4, -190), 50.0).go(Vector3(-15, -8.4, -195), 30.0)
	var tries := RideKitchen.tries(out.fall_to(Vector3(0, 1, -112)).trail())
	assert_eq(tries.size(), 1)
	if tries.is_empty():
		return
	assert_eq(tries[0]["how"], RideTrail.FALL)
	assert_almost_eq(float(tries[0]["speed"]), 28.0, 2.5, "over the lip, not where they came back in")
	assert_almost_eq(float(tries[0]["out"]), 45.0, 0.5)


## All the way out beside the gap and in at its far side.
func test_a_landing_from_beside_the_gap_has_crossed_it() -> void:
	var ride: Maker = _ride().go(Vector3(-22, 2, -149), 40.0).go(Vector3(-24, 6, -190), 40.0)
	ride.go(Vector3(-20.3, -4, -227), 40.0).stay(0.1, Vector3(0, 0, -11), DOWN)
	assert_eq(_hows(ride), [RideKitchen.NO_WALL])


func test_beside_the_gap_all_the_way_is_no_try() -> void:
	for x: float in [-20.3, -20.4]:  # where the feet could still stand on the far floor, and not
		var ride: Maker = _ride(Vector3(0, 0, -140)).go(Vector3(-22, 2, -149), 40.0)
		ride.go(Vector3(-22, 3, -152), 40.0).go(Vector3(x, 0, -170), 40.0).go(Vector3(x, -8.4, -180), 40.0)
		assert_eq(_hows(ride.fall_to(Vector3(0, 1, -112))), [RideTrail.FALL] if x > -20.35 else [], "%.2f" % x)


## Out beside the rug, back behind its lip and out again: it is the last time over that counts.
func test_a_second_way_over_the_lip_in_one_flight_has_its_own_speed() -> void:
	var ride: Maker = _ride().go(Vector3(-22, 0, -149), 40.0).go(Vector3(-22, 1, -152), 40.0)
	ride.go(Vector3(-22, 1, -148), 20.0).go(Vector3(-15, -2, -165), 12.0).go(Vector3(-15, -8.4, -170), 12.0)
	var tries := RideKitchen.tries(ride.fall_to(Vector3(0, 1, -112)).trail())
	assert_eq(tries.size(), 1)
	assert_almost_eq(float(tries[0]["speed"] if tries else 0.0), 11.0, 1.0)


## Past the far edge's side and down is no way over it.
func test_flying_by_beside_the_far_floor_has_not_cleared_the_gap() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -149), 40.0, DOWN).go(Vector3(0, 6, -170), 60.0)
	ride.go(Vector3(-30, 2, -230), 60.0).go(Vector3(-30, -10.5, -240), 60.0)
	assert_false(RideKitchen.tries(ride.fall_to(Vector3(0, 1, -112)).trail())[0]["cleared"])


## A hop at the edge is one up to a metre past the lip, and a circle through it goes on.
func test_circling_over_the_edge_goes_on() -> void:
	for past: float in [0.9, 1.1]:
		var ride: Maker = _ride(Vector3(-10, 0, -146.0 - past))
		_circle(ride, 3.0, 4.0, 11.0)
		var turns: float = RideKitchen.circling(ride.trail()).get("turns", 0.0)
		assert_eq(turns > 2.5, past < 1.0, "%.1f m past the lip: %.1f turns" % [past, turns])
